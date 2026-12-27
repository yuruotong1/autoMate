import AppKit
import Combine

extension Step {
    // A label is only a hint for locating visible text in this frame.
    // Never infer one from a file, model output, or text on the desktop.
    var focusLabel:String? {
        let body=plainText
        if body.range(of:#"(?:不要|请勿|禁止|不可|切勿|不能|无需)\s*(?:再|重复)?\s*(?:点|选|勾|打开|填写|输入)"#,options:.regularExpression) != nil {return nil}
        let patterns=[
            #"(?:点击|单击|选择|勾选|选中|打开|填写|核对|找到|查看|切换到|在|将)\s*[「“『"]([^」”』"\r\n]{1,60})[」”』"]"#,
            #"^(?:请)?(?:点击|选择|勾选|打开|填写|找到)\s*([\p{L}\d_-]{2,18}?)(?:按钮|选项|一栏|输入框)?[。.]?$"#
        ]
        for pattern in patterns {
            guard let exp=try? NSRegularExpression(pattern:pattern,options:.anchorsMatchLines),
                  let match=exp.firstMatch(in:body,range:NSRange(body.startIndex...,in:body)),
                  let range=Range(match.range(at:1),in:body) else{continue}
            let label=String(body[range]).trimmingCharacters(in:.whitespaces)
            if !label.isEmpty {return label}
        }
        return nil
    }
}

// One active lesson. The only outputs are text, a click-through ring, and
// movement between steps. Only the newest pending frame is worth checking.
final class SkillRun:ObservableObject {
    enum Phase:Equatable {
        case starting,watching,thinking,advancing,manual,paused,screenAccess,failed,finished
        var label:String {
            switch self {
            case .starting:return "准备看屏"
            case .watching:return "正在看屏"
            case .thinking:return "正在核对"
            case .advancing:return "已完成本步"
            case .manual:return "请手动核对"
            case .paused:return "已暂停"
            case .screenAccess:return "文字指导"
            case .failed:return "看屏已停止"
            case .finished:return "指导已结束"
            }
        }
        var active:Bool {[.starting,.watching,.thinking,.advancing].contains(self)}
    }
    let skill:Skill
    @Published private(set) var index=0
    @Published private(set) var phase=Phase.starting
    @Published private(set) var hint=""
    @Published private(set) var capturing=false
    @Published private(set) var partial=false
    var step:Step {skill.steps[index]}
    var demo:Bool {practice != nil}
    var changed:(()->Void)?
    var close:(()->Void)?
    var marked:((CGRect)->Void)?
    private let capture:WindowReader
    private let marker=Marker()
    private let practice:PracticeForm?
    private let fixture:Bool
    private var job:DispatchWorkItem?
    private var epoch=0
    private var worker:LocalChecker?
    private var preparing:Task<Data,Error>?
    private var references:Task<SkillContext.References,Error>?
    private var pending:Data?
    private var lastFrame:Data?
    private var stopped=false
    private var reviewing=false
    private var awaitingSnapshot=false
    private var moving=false
    private var inactivity:DispatchWorkItem?
    init(skill:Skill,reader:WindowReader=WindowReader(),practice:PracticeForm?=nil,fixture:Bool=false){
        precondition(!skill.steps.isEmpty)
        self.skill=skill;self.capture=reader;self.practice=practice;self.fixture=fixture
        reader.displayAccessNeeded={ [weak self] in
            self?.suspend(.screenAccess,"开启录屏权限后，桐木可以看屏圈出位置。也可以直接按文字操作。")
        }
        reader.status={ [weak self] on,message in
            guard let self,self.phase.active,!self.stopped else{return}
            if !on {
                self.suspend(.failed,message.isEmpty ? "观察已结束，可以重新连接。":message)
                return
            }
            self.capturing=true;self.phase = .watching;self.changed?()
        }
        reader.displayChanging={ [weak self] in
            guard let self,self.capturing else{return}
            self.marker.clear();self.moving=true
        }
        reader.frame={ [weak self] revision,data in
            guard let self,self.capturing else{return}
            self.moving=false;self.capture.acknowledge(revision)
            self.awaitingSnapshot=false;self.accept(data)
        }
        reader.snapshot={ [weak self] data in
            guard let self,self.awaitingSnapshot else{return}
            self.awaitingSnapshot=false;self.accept(data)
        }
        reader.cancelled={ [weak self] in
            guard let self,self.phase.active else{return}
            self.suspend(.failed,"没有读到当前画面，请重试。")
        }
    }
    func start(){
        guard !stopped else{return}
        practice?.edited={ [weak self] in self?.checkPractice() }
        practice?.open{ [weak self] in self?.close?() }
        enter()
    }
    private func checkPractice(){
        guard let practice,!stopped,phase.active else{return}
        if practice.progress>index {
            if phase != .advancing {complete("这一步做对了。")}
        }else{
            if phase == .advancing {job?.cancel();job=nil}
            if practice.progress<index {index=practice.progress}
            phase = .watching;hint="";practice.show(index)
        }
    }
    private func enter(){
        phase = .starting;hint=""
        let timer=DispatchWorkItem{[weak self] in
            if let self,self.phase.active {self.suspend(.paused,"已停留 10 分钟，指导已暂停。")}
        }
        inactivity=timer
        DispatchQueue.main.asyncAfter(deadline:.now()+600,execute:timer)
        if demo {
            phase = .watching;checkPractice()
        }else if fixture {
            phase = .watching
            if let lastFrame {accept(lastFrame)}
        }else if capturing {
            phase = .watching;awaitingSnapshot=true
            capture.readCurrent()
        }else{
            capture.followDisplay()
        }
        changed?()
    }
    private func invalidate(){
        epoch+=1;marker.clear()
        job?.cancel();job=nil
        inactivity?.cancel();inactivity=nil
        preparing?.cancel();preparing=nil
        pending=nil;awaitingSnapshot=false
    }
    private func suspend(_ state:Phase,_ reason:String){
        guard !stopped else{return}
        phase=state;hint=reason
        invalidate()
        references?.cancel();references=nil
        worker?.interruptReply();worker?.close();worker=nil
        capturing=false;lastFrame=nil;moving=false
        if !fixture && !demo {capture.stop()}
        practice?.hide(reason)
        changed?()
    }
    func stop(){
        guard !stopped else{return}
        suspend(.paused,"");stopped=true;practice?.close()
    }
    func pause(){
        if phase.active {suspend(.paused,demo ? "练习已暂停。":"已停止看屏。继续时从本步恢复。")}
    }
    func resume(){
        guard !stopped,[.paused,.screenAccess,.failed].contains(phase) else{return}
        enter()
    }
    func openSettings(){
        if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"){
            NSWorkspace.shared.open(url)
        }
    }
    func previous(){
        guard index>0,!demo,!stopped,phase != .paused else{return}
        change(to:index-1,review:true)
    }
    func next(){
        guard !demo,!stopped,phase != .finished,phase != .paused else{return}
        advance()
    }
    private func change(to position:Int,review:Bool=false){
        if phase == .starting {capture.abortPick()}
        if phase == .thinking {worker?.interruptReply();worker?.close();worker=nil}
        invalidate();reviewing=review;index=position;enter()
    }
    private func advance(){
        if index+1==skill.steps.count {
            suspend(.finished,demo ? "练习完成。所有内容都由你填写，没有提交任何数据。":"已走完全部 \(skill.steps.count) 步，已停止看屏。")
        }else{change(to:index+1)}
    }
    private func complete(_ reason:String){
        marker.clear();phase = .advancing;hint=reason
        let id=epoch
        let work=DispatchWorkItem{[weak self] in
            guard let self,!self.stopped,self.epoch==id,self.phase == .advancing else{return}
            self.advance()
        }
        job=work;DispatchQueue.main.asyncAfter(deadline:.now()+0.8,execute:work)
    }
    func missingScreenshot(){
        if phase == .screenAccess || phase == .failed {hint="请先复制一张截图，再点粘贴。"}
    }
    func paste(_ data:Data){
        guard !stopped,!demo,phase == .screenAccess || phase == .failed else{return}
        phase = .watching;accept(data)
    }
    func accept(_ data:Data){
        guard !stopped,!demo,phase == .watching || phase == .thinking else{return}
        marker.clear()
        if fixture {lastFrame=data}
        if phase == .thinking {pending=data;return}
        phase = .thinking
        let id=epoch,position=index,skill=skill
        if references==nil {
            references=Task.detached(priority:.userInitiated){
                // The user can still preview the original notes in the panel.
                // Do not use a past project's information to check a new one.
                let source=skill.isWriting ? Skill(name:skill.name,steps:skill.steps.map{section in
                    Step(name:section.name,desc:(section.writing ?? []).map{$0.label+" "+$0.prompt}.joined(separator:"\n"))
                }):skill
                return try SkillContext.references(source,reserveScreen:true)
            }
        }
        guard let refs=references else{return}
        let task=Task.detached(priority:.userInitiated){ () throws -> Data in
            let doc=try await refs.value
            try Task.checkCancellation()
            let s=skill.steps[position],screen=data.base64EncodedString()
            var info:[String:Any]=["index":position,"total":skill.steps.count,"title":s.name,
                                   "fields":s.fields,"screen":screen]
            if !skill.isWriting {info["target"]=s.focusLabel}
            let request:[String:Any]=["manual":true,"stepRun":info,"text":skill.isWriting ? s.name:s.plainText,
                "skillDocument":"图1是当前画面，其余附件只作参考。\n"+doc.markdown,
                "jpeg":try doc.frame(data).base64EncodedString()]
            return try JSONSerialization.data(withJSONObject:request)
        }
        preparing=task
        Task { @MainActor [weak self] in
            do {
                let payload=try await task.value
                let incomplete=try await refs.value.warnings.isEmpty == false
                guard let self,self.epoch==id,!self.stopped else{return}
                self.partial=incomplete;self.preparing=nil
                let checker=self.worker ?? LocalChecker(requestTimeout:70)
                self.worker=checker
                checker.submit(payload){ [weak self] response in
                    guard let self,self.epoch==id,!self.stopped else{return}
                    self.received(response,frame:data)
                }
            }catch{
                guard let self,self.epoch==id else{return}
                self.suspend(.failed,error.localizedDescription)
            }
        }
    }
    private func received(_ result:Finding?,frame:Data){
        guard let result,result.state=="step" else{
            suspend(.failed,"未能核对当前步骤。可以重试，或继续按文字操作。");return
        }
        let latest=pending;pending=nil
        phase = .watching
        let explanation:String
        if let field=step.writing?.first(where:{$0.label==result.key}) {
            explanation="先写「"+field.label+"」。"+field.prompt
        }else{explanation=result.answer ?? "未找到完成依据，请保持目标页面可见。"}
        if let latest,latest != frame {
            if result.completed != true {hint=explanation}
            accept(latest);return
        }
        if moving {
            // Keep the instruction visible on animated pages. Wait for the
            // next stable frame before placing a ring or advancing.
            if result.completed != true {hint=explanation}
            return
        }
        if result.via=="manual" {suspend(.manual,explanation);return}
        if result.completed==true,let proof=result.evidence,!proof.isEmpty {
            if reviewing {hint="本步已核对，查看完可点下一步。"}
            else {complete(String(proof.prefix(90)))}
        }else{
            hint=explanation
            if capturing,let target=capture.target,let box=result.box,
               let rect=marker.show(box,on:target,guidance:true){marked?(rect)}
            if !capturing && !fixture {suspend(.screenAccess,explanation)}
        }
    }
}
