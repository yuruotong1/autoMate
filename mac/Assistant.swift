import SwiftUI
import AppKit

struct WritingField:Codable,Equatable {
    let label:String
    let prompt:String
    let example:String?
}

struct Step:Codable,Identifiable,Equatable {
    var id=UUID(),name="",desc="",fields="",guide="",action="",attachment=""
    // Keep older skills readable. One editable block maps to the existing
    // title and detail fields; hidden routing metadata stays untouched.
    var otherAttachments:[String]?
    // Legacy steps store all text before the first file. Each subsequent
    // paragraph belongs immediately after its corresponding attachment.
    var afterFiles:[String]?
    var writing:[WritingField]?
    var files:[String] {
        get { (attachment.isEmpty ? []:[attachment])+(otherAttachments ?? []) }
        set {
            attachment=newValue.first ?? ""
            otherAttachments=newValue.count>1 ? Array(newValue.dropFirst()):nil
        }
    }
    var instruction:String {
        get {desc.isEmpty ? name:name+"\n"+desc}
        set {
            if let line=newValue.firstIndex(of:"\n"){
                name=String(newValue[..<line]);desc=String(newValue[newValue.index(after:line)...])
                // Preserve the newline while the user is typing a second line.
                if desc.isEmpty {name=newValue}
            }else{name=newValue;desc=""}
        }
    }
    var isBlank:Bool {instruction.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && files.isEmpty}
    mutating func attach(_ urls:[URL]){
        var paths=files
        for url in urls where url.isFileURL && !paths.contains(url.path){paths.append(url.path)}
        files=paths
    }
}
struct Skill:Codable,Identifiable,Equatable {
    var id=UUID(),name="",keys="",steps=[Step()]
    var isWriting:Bool {!steps.isEmpty && steps.allSatisfy{$0.writing?.isEmpty==false}}
    static func samples()->[Skill]{
        guard let url=Bundle.main.url(forResource:"samples",withExtension:"json"),
              let json=try? Data(contentsOf:url),
              let rows=try? JSONSerialization.jsonObject(with:json) as? [[String:Any]] else{return []}
        return rows.map { r in
            let steps=(r["steps"] as? [[String:String]] ?? []).map{s in
                Step(name:s["name"] ?? "",desc:s["desc"] ?? "",fields:s["fields"] ?? "",guide:s["guide"] ?? "")
            }
            return Skill(name:r["name"] as? String ?? "",keys:r["keys"] as? String ?? "",steps:steps)
        }
    }
}
final class Assistant:ObservableObject {
    @Published var pages:[Skill] = (UserDefaults.standard.data(forKey:"local-skills-v1").flatMap{try? JSONDecoder().decode([Skill].self,from:$0)}) ?? Skill.samples()
    @Published var compact=true
    @Published private(set) var run:SkillRun?
    var prepareRun:(()->Void)?
    var revealTarget:((CGRect)->Void)?
    @Published var following=false
    @Published var workHint=""
    var openWork:(()->Void)?
    var taskRequest:((String)->String?)?
    var showTasks:(()->Void)?
    var endFollowing:(()->Void)?
    var openWriting:((Skill)->Void)?
    func launch(_ skill:Skill,practice:PracticeForm?=nil,reader:WindowReader=WindowReader(),external:Bool=false){
        let task=skill.prepared()
        guard !task.steps.isEmpty else{return}
        stopRun();stopVoice();reset();clearChat()
        input=""
        prepareRun?()
        if task.isWriting,!external,let openWriting {openWriting(task);return}
        compact=false
        let active=SkillRun(skill:task,reader:reader,practice:practice)
        run=active
        active.marked=revealTarget
        active.close={ [weak self,weak active] in
            if self?.run === active {self?.stopRun()}
        }
        active.changed={ [weak self,weak active] in
            guard let self,let active,self.run === active else{return}
            self.observing=active.capturing;self.update?()
        }
        active.start()
        update?()
    }
    func stopRun(){
        guard let old=run else{return}
        run=nil;old.stop();observing=false;compact=true;update?()
    }
    var skills:[Skill] {
        var names=Set<String>()
        return pages.map{$0.prepared()}.filter{!$0.name.isEmpty && !$0.steps.isEmpty && names.insert($0.name).inserted}
    }
    @Published var openStep:UUID?
    @Published var hoverGap:UUID?
    var stepRects=[UUID:CGRect]()
    @Published var recording=false
    var expand:(()->Void)?
    @Published var input=""
    @Published var notice=""
    @Published var answer=""
    @Published var transcript=""
    var showReply:((String,CGRect?)->Void)?
    var annotate:((String)->Void)?
    private var screenQuestion:String?
    private var deadline:DispatchWorkItem?
    private var requestWorker:LocalChecker?
    private var history=[[String]]()
    func clearChat(){history.removeAll();answer="";showReply?("",nil)}
    @Published var listening=false
    @Published var observing=false
    @Published var working=false
    @Published var current:Skill?
    @Published var step=0
    @Published var issue=""
    var item:Step?{guard let s=current?.steps,s.indices.contains(step) else{return nil};return s[step]}
    let voice=Voice()
    private let reader:WindowReader
    static let accessNotice="未开启录屏权限 · 点此去设置"
    let marker=Marker()
    private let probe=WindowProbe()
    private func runProbe(){
        guard #available(macOS 14.4,*) else{notice="标注自检需要 macOS 14.4 或更高版本";return}
        reset();showReply?("",nil)
        let win=probe.open()
        screenQuestion="请读出会议编号的数字，框出负责人和截止日期，说出这两项是否已填。只用一句中文简短回答。"
        notice="正在读取自检窗口…"
        // Wait for AppKit to commit and the window server to composite its first frame.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.45){[weak self,weak win] in
            guard let self,let win,win.isVisible,self.screenQuestion != nil else{return}
            self.reader.probe(win)
        }
    }
    @Published var voiceStatus="准备中…"
    @Published var inputLevel=0
    private var generation=0
    var update:(()->Void)?
    init(reader:WindowReader=WindowReader()){
        self.reader=reader
        reader.displayAccessNeeded={ [weak self] in
            guard let self else{return}
            self.screenQuestion=nil
            self.notice=Self.accessNotice;self.update?()
        }
        voice.preparing={ [weak self] label in
            self?.voiceStatus=label
            if label.hasPrefix("请允许"){NSApp.activate(ignoringOtherApps:true)}
        }
        voice.meter={ [weak self] level,hint in
            guard let self,self.listening else{return}
            let units=Int(min(5,max(0,sqrt(Double(level))*27)))
            if self.inputLevel != units {self.inputLevel=units}
            if self.voiceStatus != hint {self.voiceStatus=hint}
        }
        voice.partial={ [weak self] text in
            guard let self,self.listening,self.screenQuestion==nil else{return}
            if self.transcript.isEmpty {self.reset()}
            self.transcript=text
        }
        voice.submit={ [weak self] text in
            guard let self,self.listening,self.screenQuestion==nil else{return}
            self.transcript=""
            self.route(text)
        }
        voice.ended={ [weak self] message in
            guard let self else{return}
            if self.listening,self.screenQuestion != nil {self.cancelWindowChoice()}
            self.listening=false;self.recording=false
            if message=="语音已停止" {self.input=""}
            self.transcript=""
            self.notice=message;self.update?()
        }
        reader.cancelled={ [weak self] in
            guard let self else{return}
            self.screenQuestion=nil;self.notice="已取消看屏"
        }
        reader.snapshot={ [weak self] data in
            guard let self else{return}
            let q=self.screenQuestion
            self.screenQuestion=nil
            let probeCode=self.probe.code
            self.reset()
            self.analyze(data,target:self.reader.target,ask:q,expected:probeCode)
        }
        reader.status={ [weak self] _,msg in
            self?.screenQuestion=nil
            if !msg.isEmpty {self?.notice=msg}
        }
    }
    func shutdown(){stopRun();invalidate();stopVoice()}
    func invalidate(){
        deadline?.cancel();deadline=nil
        if let old=requestWorker{
            requestWorker=nil
            DispatchQueue.global().async{old.interruptReply();old.close()}
        }
        marker.clear();generation+=1;working=false
        if screenQuestion != nil {reader.abortPick();screenQuestion=nil;probe.close()}
    }
    func editText(_ value:String){
        guard value != input else{return}
        if listening {stopVoice()}
        if current != nil || !notice.isEmpty || screenQuestion != nil {reset()}
        input=value
    }
    func cancelReply(){
        invalidate();notice="";transcript=""
    }
    func reset(){invalidate();answer="";current=nil;notice="";issue="";update?()}
    func stopVoice(){
        if listening,screenQuestion != nil {cancelWindowChoice()}
        voice.stop();listening=false;recording=false
        transcript=""
    }
    func dictate(){
        if listening {stopVoice();return}
        guard input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
        input="";reset()
        inputLevel=0;voiceStatus="准备中…";listening=true;compact=false;expand?()
        voice.begin{[weak self] in self?.recording=true}
    }
    static func screenIntent(_ text:String)->Bool {
        let t=text.replacingOccurrences(of:" ",with:"")
        if ["不要","不想","别看","不用","停止","取消","不看","别共享","别截","不许","禁止","别录","别读","不开启","关闭共享","不能看我的"].contains(where:t.contains){return false}
        if t.contains("屏幕") && ["看","读一下","读出","显示了","屏幕有什么","屏幕上","屏幕里","分析","屏幕内容","识别"].contains(where:t.contains){return true}
        return ["看下桌面","看看这里","看一下这个界面","看一下桌面","看看桌面","桌面上","你能看到我","我现在在做什么","这个界面","这个窗口","当前窗口","当前页面","这个页面","这个画面","眼前的","圈出","框出","帮我标注","标出来","用箭头","画箭头","画红框","用红框","帮我圈","标一下","指给我看","帮我指一下","看一下这里","看下这里","我现在在干","看得见吗","看得到吗","看到了什么","看见了什么","上面写了什么","你能看到什么","看图"].contains(where:t.contains)
    }
    func cancelWindowChoice(){
        probe.close()
        guard screenQuestion != nil else{return}
        reader.abortPick();screenQuestion=nil;probe.close();notice=""
    }
    func tapNotice(){
        if notice==Self.accessNotice {
            if let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"){
                NSWorkspace.shared.open(url)
            }
            notice="";return
        }
        if !probe.code.isEmpty {cancelWindowChoice();notice=""}else if let q=screenQuestion {askWindow(q)}else{notice=""}
    }
    func askWindow(_ question:String){
        probe.close();reset();showReply?("",nil)
        screenQuestion=question
        notice="正在查看当前屏幕…"
        reader.readDisplay()
    }
    private func route(_ question:String){
        let clean=question.trimmingCharacters(in:.punctuationCharacters.union(.whitespacesAndNewlines))
        if ["停止观察","暂停观察","停止跟随","停止跟随文档","停止","暂停"].contains(clean){
            endFollowing?();stopRun();notice="已停止";update?();return
        }
        if ["打开工作台","工作台","回到工作台","查看工作台"].contains(clean),let openWork {
            openWork();return
        }
        if ["打开待办","我的待办","查看待办","看看待办","待办列表","看看我的待办"].contains(clean),let showTasks {
            showTasks();return
        }
        if let result=taskRequest?(question) {
            answer=result
            showReply?(result,nil)
            update?()
            return
        }
        if let task=skills.first(where:{question=="运行"+$0.name || question=="启动"+$0.name || question=="指导"+$0.name}){
            launch(task);return
        }
        if ["打开画板","打开标注","/画板"].contains(question.trimmingCharacters(in:.punctuationCharacters)) || question=="/画板"{annotate?("");return}
        if Self.screenIntent(question){askWindow(question);return}
        analyze(nil,ask:question)
    }
    func send(){
        let value=input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty else{return}
        probe.close();stopVoice();reset();input=""
        if value=="/标注自检" {runProbe();return}
        if value=="/收音自检" {
            input="";listening=true;voiceStatus="正在测试麦克风…"
            voice.testMicrophone()
            return
        }
        if value=="/语音自检" {
            input="";listening=true;voiceStatus="正在自检，无需说话…"
            voice.checkRecognition()
            return
        }
        route(value)
    }
    func pastePicture(){
        stopVoice();if run==nil {reset()}
        guard let pic=NSImage(pasteboard:.general),let image=pic.cgImage(forProposedRect:nil,context:nil,hints:nil) else {if let run {run.missingScreenshot()}else{notice="请先复制一张截图";update?()};return}
        let scale=min(1,1600/Double(image.width),1400/Double(image.height))
        let w=max(1,Int(Double(image.width)*scale)),h=max(1,Int(Double(image.height)*scale))
        guard let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return}
        c.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        guard let scaled=c.makeImage(),let data=NSBitmapImageRep(cgImage:scaled).representation(using:.jpeg,properties:[.compressionFactor:0.9]) else{return}
        if let run {run.paste(data);return}
        let question=input.isEmpty ? "简要说明这张截图的主要内容。":input
        input="";analyze(data,ask:question)
    }
    private func analyze(_ image:Data?,target:MarkTarget?=nil,ask question:String?,expected:String=""){
        // The checker needs no attachment paths, action IDs, notes, or step instructions.
        let id=generation,source=skills
        let list:[[String:Any]]=source.map{ skill in
            ["name":skill.name,"keys":skill.keys,
             "steps":skill.steps.map{["fields":$0.fields,"guide":$0.guide]}]
        }
        let question=question ?? ""
        var req:[String:Any]=["flows":list,"text":question,"manual":true]
        if image==nil {req["history"]=history}
        if let image=image{req["jpeg"]=image.base64EncodedString()}
        guard let payload=try? JSONSerialization.data(withJSONObject:req) else{return}
        working=true
        let receive:(Finding?)->Void={ [weak self] result in
            guard let self,self.generation==id else{return}
            self.deadline?.cancel();self.deadline=nil
            self.requestWorker?.close();self.requestWorker=nil
            self.working=false
            if result?.state=="matched",source != self.skills {
                self.notice="技能已更新，请重新检查";return
            }
            if let r=result,r.state=="chat",let text=r.answer,!text.isEmpty {
                self.answer=text
                var anchor:CGRect?
                if let target,let box=r.box {anchor=self.marker.show(box,on:target,others:r.others ?? [])}
                self.showReply?(text,anchor)
                if !expected.isEmpty {
                    let ok=r.via=="gemma4-vision" && text.contains(expected)
                    let count=String(self.marker.boxes.count)
                    let found=(r.box==nil ? 0:1)+(r.others?.count ?? 0)
                    let detail=ok ? "编号 "+expected+" 一致":String(text.prefix(14))
                    let info=target==nil ? "无窗口位置":self.marker.problem
                    let status=info.isEmpty ? count+" 框 "+String(self.marker.arrowCount)+" 箭头":info+" "+String(found)
                    self.notice=detail+" · "+status
                }
                if r.via=="gemma4",image==nil {
                    self.history.append([question,text])
                    self.history=Array(self.history.suffix(3))
                }
                self.update?()
            }else{
                self.present(result,target:target)
            }
        }
        // A stalled helper never owns the next turn's input or queue.
        let worker=LocalChecker()
        requestWorker=worker
        let timer=DispatchWorkItem{[weak self] in
            guard let self,self.generation==id,self.working else{return}
            self.cancelReply();self.notice="这次回复超时，可直接再问"
        }
        deadline=timer
        DispatchQueue.main.asyncAfter(deadline:.now()+22,execute:timer)
        worker.submit(payload,completion:receive)
    }
    private func present(_ result:Finding?,target:MarkTarget?) {
        if let f=result,let i=f.i,let j=f.at,skills.indices.contains(i),skills[i].steps.indices.contains(j) {
            current=skills[i];step=j;issue=f.key ?? "";notice=""
            if let target,let box=f.box,!issue.isEmpty,let rect=marker.show(box,on:target){
                showReply?("请核对"+issue+"。"+(item?.desc ?? ""),rect)
            }
        }else{
            marker.clear()
            current=nil
            switch result?.state {
            case "none":notice="没有匹配的场景，点右侧菜单选择"
            case "paused":notice="已暂停，未启动流程。"
            case "tie":notice="匹配到多个场景，点右侧菜单选择"
            default:notice="本地工具未响应，请重新尝试。"
            }
        }
        update?()
    }
    static func request(_ data:Data)->Finding? {LocalChecker.once(data)}
}
