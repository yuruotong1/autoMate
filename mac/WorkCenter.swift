import AppKit
import Combine
import CryptoKit
import UniformTypeIdentifiers

extension WorkScene {
    static func catalog(_ skills:[Skill])->[WorkScene] {
        let separators=CharacterSet(charactersIn:",，、\n;；")
        var list=[WorkScene]()
        for skill in skills {
            var checks=[WorkCheck]()
            for step in skill.steps {
                let title = skill.name+" › "+step.name
                if let fields=step.writing {
                    for field in fields {
                        checks.append(WorkCheck(label:field.label,source:title,advice:field.prompt))
                    }
                }else{
                    for name in step.fields.components(separatedBy:separators) {
                        let field=name.trimmingCharacters(in:.whitespacesAndNewlines)
                        if !field.isEmpty {checks.append(WorkCheck(label:field,source:title,advice:step.desc))}
                    }
                }
            }
            guard !checks.isEmpty else{continue}
            let keys=skill.keys.components(separatedBy:separators)
            list.append(WorkScene(id:skill.id.uuidString,name:skill.name,keywords:keys,checks:checks))
        }
        if !list.contains(where:{$0.name.contains("方法开发计划书")}) {list.append(.plan)}
        return list
    }
}

extension WorkInput {
    static func fingerprint(_ key:String)->String {
        SHA256.hash(data:Data(key.utf8)).map{String(format:"%02x",$0)}.joined()
    }
    static func file(_ url:URL)throws->WorkInput {
        guard url.isFileURL,let attrs=try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.isSymbolicLinkKey]),
              attrs.isRegularFile==true,attrs.isSymbolicLink != true,let size=attrs.fileSize,
              size<=32*1024*1024 else{throw ReadFailure.invalid}
        let body:String,partial:Bool
        if let image=MaterialImage.thumbnail(url,limit:2600){
            body=SkillContext.ocr(image);partial=true
        }else if let (doc,truncated)=SkillContext.document(url,limit:100000){
            body=String(doc.prefix(100000));partial=truncated || doc.count>100000
        }else{throw ReadFailure.noText}
        guard !body.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{throw ReadFailure.noText}
        return WorkInput(key:fingerprint(url.standardizedFileURL.path),title:url.lastPathComponent,
                         text:body.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n"),partial:partial)
    }
    enum ReadFailure:String,LocalizedError {
        case invalid="请选择不超过 32 MB 的本地文件。"
        case noText="没有读到文字。请尝试粘贴正文或选取清晰截图。"
        var errorDescription:String?{rawValue}
    }
}

final class WorkCenter:ObservableObject {
    @Published private(set) var ledger=WorkLedger()
    @Published private(set) var scenes=[WorkScene]()
    @Published private(set) var writing=[Skill]()
    @Published var selection:UUID?
    @Published private(set) var inbox=[WorkReport]()
    @Published var message=""
    @Published private(set) var busy=false
    @Published private(set) var alert:WorkTodo?
    @Published private(set) var alertCount=0
    @Published private(set) var alertEarly=false
    @Published var taskListRequest=0
    @Published private(set) var intakeRequest=0
    @Published private var notes=[String:[MeetingAction]]()
    private(set) var noteSource:WorkReport?
    var reminder:((WorkTodo?,Bool,Int)->Void)?
    lazy var follow=WorkFollow(center:self)
    private var inputs=[String:WorkInput]()
    private var damaged=false
    private let file:URL
    private var pages:AnyCancellable?
    private var timer:Timer?
    var attention:((String?)->Void)?
    private var sources=[String:URL]()
    private var stamp=[String:Date]()
    private var reading=Set<String>()
    init(model:Assistant,store:URL?=nil){
        file=store ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("桐木/Workspace/records.json")
        do{ledger=try WorkLedger.load(file)}
        catch{damaged=true;message=error.localizedDescription}
        pages=model.$pages.sink{[weak self] pages in
            let valid=pages.map{$0.prepared()}.filter{!$0.name.isEmpty}
            let scenes=WorkScene.catalog(valid)
            self?.scenes=scenes
            self?.writing=valid.filter(\.isWriting)+(scenes.contains(.plan) ? [Skill.standardPlan]:[])

        }
    }
    func start(){
        guard timer==nil else{return}
        timer=Timer.scheduledTimer(withTimeInterval:6,repeats:true){[weak self] _ in self?.tick()}
        tick()
    }
    func tick(_ now:Date=Date()){
        refreshAlerts(now)
        guard !busy else{return}
        for (key,url) in sources where !reading.contains(key) {
            guard let date=(try? FileManager.default.attributesOfItem(atPath:url.path))?[.modificationDate] as? Date,
                  date != stamp[key] else{continue}
            read([url],watch:true)
            break
        }
    }
    @discardableResult func change(_ body:(inout WorkLedger)throws->Void)->Bool {
        guard !damaged else{message=WorkLedger.Error.damaged.localizedDescription;return false}
        do{
            var next=ledger
            try body(&next)
            try next.save(file)
            ledger=next;message=""
            if alert != nil {refreshAlerts(Date())}
            return true
        }catch{message=error.localizedDescription;return false}
    }
    func refreshAlerts(_ now:Date=Date()){
        let due=ledger.todos.filter{$0.needsAlert(now)}.sorted{a,b in
            if a.isEarly(now) != b.isEarly(now){return !a.isEarly(now)}
            return (a.nextAlert ?? now)<(b.nextAlert ?? now)
        }
        let next=due.first
        let early=next?.isEarly(now)==true
        guard alert != next || alertEarly != early || alertCount != due.count else{return}
        alertEarly=early;alertCount=due.count;alert=next
        attention?(next.map{(early ? "即将到期 · ":"已到期 · ")+$0.title})
        reminder?(next,early,due.count)
    }
    func acknowledge(_ item:WorkTodo,delay:Bool=false,now:Date=Date()){
        guard var task=ledger.todos.first(where:{$0.id==item.id}),task.needsAlert(now),task.due==item.due else{return}
        if task.isEarly(now) {task.earlySeen=now}
        else if delay {task.snoozedUntil=now.addingTimeInterval(3600);task.reminded=nil}
        else {task.reminded=now}
        if change({$0.changeTask(task,now:now)}) {refreshAlerts(now)}
    }

    func projectName(_ id:UUID)->String {
        ledger.projects.first{$0.id==id}?.name ?? "个人待办"
    }

    func captureTask(_ input:String,quick:Bool=false,project:UUID?=nil,now:Date=Date())->String? {
        guard let request=TaskIntent.parse(input,quick:quick,now:now) else{return nil}
        guard !request.title.isEmpty else{return "试试「明天下午三点提醒我核对方法名称」。"}
        let matches=ledger.projects.filter{candidate in
            WorkReview.containsID(request.title,candidate.code) ||
              ([candidate.name]+candidate.aliases).contains{WorkReview.containsID(request.title,$0)}
        }
        let group:UUID
        if matches.count>1 || (project != nil && matches.first != nil && matches.first?.id != project) {
            group=WorkTodo.personal
        }else{group=matches.first?.id ?? project ?? WorkTodo.personal}
        let duplicate=ledger.todos.first{ t in
            guard t.project==group,!t.done else{return false}
            if t.title==request.title,t.due==request.due{return true}
            return t.commandKey==request.duplicateKey && abs((t.created ?? .distantPast).timeIntervalSince(now))<60
        }
        var task=duplicate ?? WorkTodo(project:group,title:request.title,commandKey:request.duplicateKey,created:now)
        if duplicate==nil {
            task.reschedule(request.due,now:now,warn:false)
            task.timeUnclear=request.needsTime
            guard change({$0.changeTask(task,now:now)}) else{return "未能保存待办。"+message}
        }
        let when=task.due.map{WorkTodo.timeLabel($0)+" 提醒"} ??
            (task.timeUnclear==true ? "时间待确认，尚未安排提醒":"未设提醒")
        return (duplicate==nil ? "已记下":"已经记过")+" · "+projectName(group)+"\n"+task.title+"\n"+when
    }
    func noteSummary(_ report:WorkReport)->String? {
        guard report.checked==0 || (report.checked==report.issues.count && report.issues.allSatisfy({$0.kind == .absent})),
              let items=notes[report.id],!items.isEmpty else{return nil}
        return "识别到 "+String(items.count)+" 条待办"
    }
    func suggestedTasks(for report:WorkReport)->[MeetingAction] {
        guard let items=notes[report.id] else{return []}
        return items.filter{action in
            let key=WorkLedger.noteKey(report.id,action)
            let deadline=WorkLedger.parseDate(action.deadline)
            return !ledger.todos.contains{task in
                task.commandKey==key ||
                (task.title==action.title && task.due==deadline && task.owner==action.owner &&
                 task.project==(report.project ?? WorkTodo.personal))
            }
        }
    }
    func keepNote(_ report:WorkReport,_ action:MeetingAction,now:Date=Date()){
        guard let latest=inbox.first(where:{$0.id==report.id}) ?? ledger.reports.first(where:{$0.id==report.id}),
              latest.project==report.project,suggestedTasks(for:latest).contains(action) else{return}
        var task=WorkTodo(project:report.project ?? WorkTodo.personal,title:action.title,owner:action.owner,
            evidence:report.title+" · 第 "+String(action.line)+" 行",manual:true,
            commandKey:WorkLedger.noteKey(report.id,action),created:now)
        let deadline=WorkLedger.parseDate(action.deadline)
        task.reschedule(deadline,now:now)
        task.timeUnclear=deadline==nil
        change{$0.changeTask(task,now:now)}
    }
    private func suggest(_ input:WorkInput,_ report:WorkReport) {
        noteSource=nil
        if notes[input.key] != nil {notes[input.key]=nil}
        guard !report.reference,!input.key.hasPrefix("image:"),!input.partial || input.key.hasPrefix("paste:"),
              ledger.pendingKeys?.contains(input.key) != true else{return}
        var matches=[MeetingAction]()
        if report.project==nil || report.partial {
            var full=input
            full.partial=false
            let probe=report.partial ? WorkReview.inspect(full,scenes:scenes,projects:ledger.projects,binding:ledger.bindings[input.key]):report
            matches=probe.actions ?? []
        }
        if matches.isEmpty && report.actions==nil {
            matches=WorkMinutes.suggestions(input.lines)
        }
        if !matches.isEmpty {noteSource=report;notes[input.key]=Array(matches.prefix(20))}
    }
    func check(_ input:WorkInput,watch:Bool=false,importing:Bool=false){
        inputs[input.key]=input
        if !watch {intakeRequest+=1}
        var next=ledger
        var report=WorkReview.inspect(input,scenes:scenes,projects:ledger.projects,binding:ledger.bindings[input.key])
        if importing,!watch,let project=WorkIntake.project(for:input,review:report,scenes:scenes,ledger:ledger) {
            do {
                try next.setProject(project)
                report=WorkReview.inspect(input,scenes:scenes,projects:next.projects)
                report.reason="从正文识别项目名称或编号"
            }catch{message=error.localizedDescription}
        }
        var recorded=false
        if let old=ledger.reports.first(where:{$0.id==report.id}),
           old.project != report.project || old.sceneID != report.sceneID || !report.canRecord {
            change{$0.hold(report.id)}
        }
        if ledger.pendingKeys?.contains(report.id)==true {
            message="文件内容与上次归类不同，已暂停比对。请重新选择项目和场景。"
        }else if report.canRecord {
            let modified=next.record(report)
            recorded = !modified || change{$0=next}
            if modified && watch && recorded {
                let count=ledger.compared(report).issues.count
                attention?(count==0 ? "重新核对后未发现规则内问题":"文件有更新 · \(count) 项待核对")
            }
        }
        inbox.removeAll{$0.id==input.key}
        if !recorded {inbox.insert(report,at:0)}
        if !watch {selection=recorded ? report.project:nil}
        let active=noteSource
        suggest(input,report)
        if watch && active?.id != report.id {noteSource=active}
    }
    func classify(_ key:String,project:UUID?,scene:String?){
        guard let input=inputs[key] else{message="请重新打开原文件后归类。";return}
        let binding=WorkBinding(project:project,scene:scene)
        let review=WorkReview.inspect(input,scenes:scenes,projects:ledger.projects,binding:binding)
        guard review.project==project else{message=review.reason;return}
        guard change({$0.assign(key,to:binding)}) else{return}
        check(input)
    }
    @discardableResult func forget(_ key:String)->Bool{
        guard change({$0.forgetReport(key)}) else{return false}
        inbox.removeAll{$0.id==key}
        notes[key]=nil
        if noteSource?.id==key {noteSource=nil}
        inputs[key]=nil;sources[key]=nil;stamp[key]=nil;return true
    }
    func removeProject(_ id:UUID)->Bool {
        let keys=Set(ledger.reports.filter{$0.project==id}.map(\.id)+inbox.filter{$0.project==id}.map(\.id))
        guard change({$0.remove(id)}) else{return false}
        follow.stop()
        inbox.removeAll{keys.contains($0.id)}
        if noteSource?.project==id {noteSource=nil}
        for key in keys {inputs[key]=nil;sources[key]=nil;stamp[key]=nil;notes[key]=nil}
        selection=nil
        return true
    }
    func refresh(_ project:UUID){
        let keys=ledger.reports.filter{$0.project==project}.map(\.id)
        for key in keys {if let input=inputs[key]{check(input,watch:true)}}
    }
    func loadSample(){
        check(WorkInput(key:"demo:test",title:"示例 · 测试记录",text:"产品名称：温度记录仪\n软件版本：v2.1\n测试环境：室温 23 ℃\n预期结果：偏差小于 1 ℃\n实际结果：通过\n证据编号：待补充",historical:true))
    }
    func sampleText(_ key:String)->String? {inputs[key]?.text}
    func hasInput(_ key:String)->Bool {inputs[key] != nil}
    func isFollowing(_ key:String)->Bool {sources[key] != nil}
    func stopFollowing(_ key:String){sources[key]=nil;stamp[key]=nil;objectWillChange.send()}
    func readPicture(_ image:CGImage){
        guard !busy else{return}
        busy=true;message=""
        let job=Task.detached(priority:.userInitiated){SkillContext.ocr(image)}
        Task{@MainActor [weak self] in
            let words=await job.value
            self?.busy=false;self?.receiveText(words,image:true)
        }
    }
    func checkAsDocument(_ key:String){
        guard var input=inputs[key],key.hasPrefix("paste:"),input.partial else{return}
        input.partial=false
        check(input,importing:true)
    }
    func chooseFiles(){
        guard !busy else{return}
        let panel=NSOpenPanel()
        panel.allowsMultipleSelection=true
        panel.prompt="核对文件"
        panel.message="本机核对 Word、PDF、文本和截图。本次运行期间会在文件更新后重新核对，可随时停止。"
        panel.allowedContentTypes=[.pdf,.image,.plainText,.rtf]+["doc","docx","md","csv"].compactMap{UTType(filenameExtension:$0)}
        panel.begin{[weak self] result in
            if result == .OK {self?.read(panel.urls)}
        }
    }
    func read(_ urls:[URL],watch:Bool=false){
        guard !busy,!urls.isEmpty else{return}
        guard urls.count<=20 else{message="每次最多核对 20 份文档。";return}
        busy=true;message=""
        let keys=urls.map{WorkInput.fingerprint($0.standardizedFileURL.path)}
        reading.formUnion(keys)
        let batch=Task.detached(priority:.userInitiated){
            urls.map{ url in
                let date=(try? FileManager.default.attributesOfItem(atPath:url.path))?[.modificationDate] as? Date
                return (url,date,Result{try WorkInput.file(URL(fileURLWithPath:url.path))})
            }
        }
        Task{@MainActor [weak self] in
            let results=await batch.value
            guard let self else{return}
            self.busy=false;self.reading.subtract(keys)
            var errors=[String]()
            for (i,item) in results.enumerated(){
                let (url,date,result)=item
                if watch && self.sources[keys[i]]==nil{continue}
                switch result{
                case .success(let input):
                    self.sources[input.key]=url;self.stamp[input.key]=date
                    self.check(input,watch:watch,importing:!watch)
                case .failure(let error):
                    self.stopFollowing(keys[i])
                    errors.append(url.lastPathComponent+" · "+error.localizedDescription)
                }
            }
            if urls.count>1 && !watch {self.selection=nil}
            if !errors.isEmpty {self.message=errors.joined(separator:"\n")}
        }
    }
}
