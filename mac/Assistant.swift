import SwiftUI
import AppKit

struct Step:Codable,Identifiable,Equatable {
    var id=UUID(),name="",desc="",fields="",guide="",action="",attachment=""
    // Keep older skills readable. One editable block maps to the existing
    // title and detail fields; hidden routing metadata stays untouched.
    var otherAttachments:[String]?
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
    @Published var skills:[Skill] = (UserDefaults.standard.data(forKey:"local-skills-v1").flatMap{try? JSONDecoder().decode([Skill].self,from:$0)}) ?? Skill.samples()
    @Published var compact=true
    @Published var savingSkill=false
    @Published var openStep:UUID?
    @Published var hoverGap:UUID?
    var stepRects=[UUID:CGRect]()
    @Published var recording=false
    @Published var details=false
    var expand:(()->Void)?
    var fold:(()->Void)?
    @Published var input=""
    @Published var notice=""
    @Published var answer=""
    @Published var transcript=""
    var showReply:((String,CGRect?)->Void)?
    var annotate:((String)->Void)?
    private var screenQuestion:String?
    private var readingDisplay=false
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
    @Published var note=""
    @Published var selected:UUID?
    var item:Step?{guard let s=current?.steps,s.indices.contains(step) else{return nil};return s[step]}
    let voice=Voice()
    private let reader=WindowReader()
    let marker=Marker()
    private let probe=WindowProbe()
    private func runProbe(){
        guard #available(macOS 14.4,*) else{notice="标注自检需要 macOS 14.4 或更高版本";return}
        endFollow();reset();manual=true;showReply?("",nil)
        readingDisplay=false
        let win=probe.open()
        screenQuestion="请读出会议编号的数字，框出负责人和截止日期，说出这两项是否已填。只用一句中文简短回答。"
        notice="正在读取自检窗口…"
        // Wait for AppKit to commit and the window server to composite its first frame.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.45){[weak self,weak win] in
            guard let self,let win,win.isVisible,self.screenQuestion != nil else{return}
            self.reader.probe(win)
        }
    }
    @Published var spokenReplies=false
    @Published var voiceStatus="准备中…"
    @Published var inputLevel=0
    private var generation=0
    private let watcher=LocalChecker()
    private var hints=HintBudget()
    private var pending:(revision:Int,data:Data)?
    private var canWatch:Bool {observing && !manual && !listening && input.isEmpty && (compact || item != nil)}
    private var ongoing:Int?
    var update:(()->Void)?
    private var lastHint=""
    private var manual=false
    init(){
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
            self.listening=false;self.recording=false;self.spokenReplies=false
            if message=="语音已停止" {self.input=""}
            self.transcript=""
            self.notice=message;self.update?()
        }
        reader.cancelled={ [weak self] in
            guard let self else{return}
            self.screenQuestion=nil;self.manual=false;self.notice=self.readingDisplay ? "已取消看屏":"已取消窗口选择"
        }
        reader.snapshot={ [weak self] data in
            guard let self else{return}
            let q=self.screenQuestion
            self.screenQuestion=nil
            let probeCode=self.probe.code
            self.reset();self.manual=true;self.expand?()
            self.analyze(data,target:self.reader.target,ask:q,expected:probeCode)
        }
        reader.status={ [weak self] on,msg in
            guard let self=self else{return}
            self.observing=on;if !msg.isEmpty {self.notice=msg;self.expand?()};self.pending=nil;self.lastHint=""
            self.hints=HintBudget()
            if !on {self.watcher.close();self.screenQuestion=nil}
            if on && !self.manual && self.input.isEmpty {self.fold?()}
            if !on && !self.manual {
                self.invalidate(); self.current=nil
            }
            self.update?()
        }
        reader.frame={ [weak self] revision,data in
            guard let self,self.canWatch else{return}
            if self.ongoing != nil {self.pending=(revision,data);return}
            self.analyze(data,revision:revision)
        }
    }
    func shutdown(){invalidate();stopVoice();if observing {reader.stop()};watcher.close()}
    private func drain(){
        guard let next=pending else{return}
        pending=nil
        if canWatch && next.revision==reader.revision {analyze(next.data,revision:next.revision)}
    }
    func invalidate(){
        deadline?.cancel();deadline=nil
        if let old=requestWorker{
            requestWorker=nil
            DispatchQueue.global().async{old.interruptReply();old.close()}
        }
        marker.clear();generation+=1;ongoing=nil;working=false;pending=nil
        if screenQuestion != nil {reader.abortPick();screenQuestion=nil;probe.close()}
    }
    func editText(_ value:String){
        guard value != input else{return}
        if listening {stopVoice()}
        if current != nil || !notice.isEmpty || screenQuestion != nil {reset()}
        input=value
    }
    func cancelReply(){
        invalidate();manual=false;notice="";transcript=""
    }
    func reset(){invalidate();answer="";details=false;current=nil;manual=false;notice="";issue="";note="";lastHint="";update?()}
    func stopVoice(){
        if listening,screenQuestion != nil {cancelWindowChoice()}
        voice.stop();listening=false;recording=false;spokenReplies=false
        transcript=""
    }
    func dictate(){
        if listening {stopVoice();return}
        guard input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
        input="";reset()
        inputLevel=0;voiceStatus="准备中…";listening=true;compact=false;expand?()
        voice.begin{[weak self] enabled in
            self?.recording=true
            self?.spokenReplies=enabled
        }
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
        reader.abortPick();screenQuestion=nil;probe.close();notice="";manual=false
    }
    func tapNotice(){
        if !probe.code.isEmpty {cancelWindowChoice();notice=""}else if let q=screenQuestion {askWindow(q,display:readingDisplay)}else{notice=""}
    }
    enum CaptureScope {case followedWindow,currentDisplay,chooseWindow}
    static func captureScope(voice:Bool,following:Bool)->CaptureScope {
        if following {return .followedWindow}
        return voice ? .currentDisplay:.chooseWindow
    }
    func askWindow(_ question:String,display:Bool=false){
        probe.close();reset();manual=true
        showReply?("",nil)
        screenQuestion=question.isEmpty ? "简要解释当前窗口，指出主要内容。":question
        let scope=Self.captureScope(voice:display,following:observing)
        readingDisplay=scope == .currentDisplay
        notice=observing ? "正在读取所选窗口…" : readingDisplay ?
            (CGPreflightScreenCaptureAccess() ? "正在查看当前屏幕…":"请在系统提示中选择屏幕"):"请选择要看的窗口"
        expand?()
        switch scope {
        case .followedWindow:reader.readCurrent()
        case .currentDisplay:reader.readDisplay()
        case .chooseWindow:reader.select(once:true)
        }
    }
    private func route(_ question:String){
        manual=true
        if ["打开画板","打开标注","/画板"].contains(question.trimmingCharacters(in:.punctuationCharacters)) || question=="/画板"{annotate?("");return}
        if Self.screenIntent(question){askWindow(question,display:listening);return}
        analyze(nil,ask:question)
    }
    func checkWindow(){
        guard !observing && !working else{return}
        stopVoice()
        reader.select(once:true)
    }
    func toggleWatch(){
        if observing{reader.stop();return}
        guard !working else{return}
        guard input.isEmpty else{notice="请先清空输入，再跟随窗口";expand?();return}
        stopVoice();reset();reader.select(once:false)
    }
    func endFollow(){if observing {reader.stop()}}
    func save(_ skill:Skill){
        if let i=skills.firstIndex(where:{$0.id==skill.id}){skills[i]=skill}else{skills.append(skill)}
        selected=skill.id
        if let data=try? JSONEncoder().encode(skills){UserDefaults.standard.set(data,forKey:"local-skills-v1")}
        reset()
    }
    func start(_ skill:Skill){
        endFollow();reset();stopVoice();manual=true;current=skill;step=0;expand?();update?()
    }
    func next(){
        guard let f=current else{return}
        manual=true;endFollow();invalidate()
        if step+1<f.steps.count{step+=1;issue="";note=""}
        else{reset();notice="流程完成 · "+f.name}
        update?()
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
        if ["停止观察","暂停观察","停止","暂停"].contains(value){if observing{reader.stop()};notice="已停止";update?();return}
        route(value)
    }
    func pastePicture(){
        endFollow();stopVoice();reset()
        guard let pic=NSImage(pasteboard:.general),let image=pic.cgImage(forProposedRect:nil,context:nil,hints:nil) else {notice="请先复制一张截图";update?();return}
        let scale=min(1,1600/Double(image.width),1400/Double(image.height))
        let w=max(1,Int(Double(image.width)*scale)),h=max(1,Int(Double(image.height)*scale))
        guard let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return}
        c.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        guard let scaled=c.makeImage(),let data=NSBitmapImageRep(cgImage:scaled).representation(using:.jpeg,properties:[.compressionFactor:0.9]) else{return}
        let question=input.isEmpty ? "简要说明这张截图的主要内容。":input
        manual=true;input="";analyze(data,ask:question)
    }
    private func analyze(_ image:Data?,revision:Int?=nil,target:MarkTarget?=nil,ask:String?=nil,expected:String=""){
        let id=generation,watch = revision != nil
        let voiceTurn=listening && ask != nil
        // The checker needs no attachment paths, action IDs, notes, or step instructions.
        let list:[[String:Any]]=skills.map{ skill in
            ["name":skill.name,"keys":skill.keys,
             "steps":skill.steps.map{["fields":$0.fields,"guide":$0.guide]}]
        }
        let question=ask ?? ""
        var req:[String:Any]=["flows":list,"text":question]
        if !watch && ask != nil {
            req["manual"]=true
            if image==nil {req["history"]=history}
        }
        if let image=image{req["jpeg"]=image.base64EncodedString()}
        guard let payload=try? JSONSerialization.data(withJSONObject:req) else{return}
        ongoing=id;working = !watch
        let receive:(Finding?)->Void={ [weak self] result in
            guard let self,self.generation==id else{return}
            self.deadline?.cancel();self.deadline=nil
            self.requestWorker?.close();self.requestWorker=nil
            self.ongoing=nil
            self.working=false
            if let revision {
                defer {self.drain()}
                guard self.canWatch, revision==self.reader.revision else{return}
                guard let result,result.state != "failed" else{
                    self.reader.stop("观察已暂停，本机识别失败")
                    return
                }
                self.reader.acknowledge(revision)
                self.present(result,watch:true,target:self.reader.target)
            } else {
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
                    self.manual=false
                    if r.via=="gemma4",image==nil {
                        self.history.append([question,text])
                        self.history=Array(self.history.suffix(3))
                    }
                    self.update?()
                }else{
                    self.present(result,watch:false,target:target)
                }
                if voiceTurn && self.listening {
                    let suggestion=self.issue.isEmpty ? self.item?.instruction : "请补充"+self.issue
                    self.voice.speak(self.answer.isEmpty ? (suggestion ?? self.notice) : self.answer)
                }
            }
        }
        if watch {watcher.submit(payload,completion:receive);return}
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
    private func present(_ result:Finding?,watch:Bool,target:MarkTarget?) {
        if let f=result,let i=f.i,let j=f.at,skills.indices.contains(i),skills[i].steps.indices.contains(j) {
            let hint=skills[i].id.uuidString+":"+String(j)+":"+(f.key ?? "")
            if watch && lastHint==hint {return}
            let surface = !watch || hints.allow(hint,at:ProcessInfo.processInfo.systemUptime)
            lastHint=hint
            if watch && !surface && compact {current=nil;return}
            current=skills[i];step=j;issue=f.key ?? "";note=f.note ?? "";notice=""
            if surface,let target,let box=f.box,!issue.isEmpty,let rect=marker.show(box,on:target){
                showReply?("请核对"+issue+"。"+(item?.desc ?? ""),rect)
            }
        }else{
            marker.clear()
            if watch && current != nil {compact=true}
            current=nil;lastHint=""
            switch result?.state {
            case "none":notice=watch ? "" : "没有匹配的技能，点右侧菜单选择"
            case "paused":notice=watch ? "" : "已暂停，未启动流程。"
            case "tie":notice=watch ? "" : "匹配到多个技能，点右侧菜单选择"
            default:notice="本地工具未响应，请重新尝试。"
            }
        }
        update?()
    }
    static func request(_ data:Data)->Finding? {LocalChecker.once(data)}
    func quicker(){
        guard let a=item?.action.trimmingCharacters(in:.whitespacesAndNewlines),!a.isEmpty,
              let code=a.addingPercentEncoding(withAllowedCharacters:CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"-_."))),
              let url=URL(string:"quicker:runaction:"+code),
              let target=NSWorkspace.shared.urlForApplication(toOpen:url) else{
            notice="未找到支持 Quicker 协议的应用";update?();return
        }
        let dialog=NSAlert();dialog.messageText="运行 Quicker 动作？";dialog.informativeText=target.lastPathComponent+" · "+a
        dialog.addButton(withTitle:"取消");dialog.addButton(withTitle:"运行")
        if dialog.runModal() == .alertSecondButtonReturn {NSWorkspace.shared.open(url)}
    }
}
