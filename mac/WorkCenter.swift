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
    @Published private(set) var loading=false
    private struct Import {
        let url:URL
        let key:String
        let replacing:String?
        let id=UUID()
    }
    private var pendingFiles=[Import]()
    private var fileErrors=[String]()
    private var batchKeys=Set<String>()
    private var batchResults=[String]()
    @Published private(set) var openedKeys=[String]()
    func clearOpened(){openedKeys=[]}
    func visibleReports(query:String)->[WorkReport] {
        let pending=selection==nil ? inbox:[]
        let pendingKeys=Set(inbox.map(\.id))
        let stored=ledger.reports.filter{(selection==nil || selection==$0.project) && !pendingKeys.contains($0.id)}
        let rank=Dictionary(uniqueKeysWithValues:openedKeys.enumerated().map{($0.element,$0.offset)})
        return (pending+stored).sorted{
            let a=rank[$0.id] ?? Int.max,b=rank[$1.id] ?? Int.max
            return a==b ? $0.date>$1.date:a<b
        }.filter{
            query.isEmpty || ($0.title+$0.scene).localizedCaseInsensitiveContains(query)
        }
    }
    private var polling=false
    private var rescan=false
    var busy:Bool {loading || polling}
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
    private let storage:WorkStore
    @Published var recoveryNotice=""
    @Published private(set) var undoTitle=""
    @Published private(set) var restoredTitle=""
    private var removals=[(title:String,action:()throws->Bool)]()
    private var expiry:DispatchWorkItem?
    var storageProblem:String? {
        if damaged {return "无法打开工作台，已停止保存并保护原文件。"}
        if storage.unprotected {return "本机恢复副本暂时不可用。请检查磁盘空间和访问权限。"}
        return nil
    }
    func showStorage(){NSWorkspace.shared.open(storage.file.deletingLastPathComponent())}
    private var pages:AnyCancellable?
    private var timer:Timer?
    var attention:((String?)->Void)?
    private var sources=[String:WorkFile]()
    private var stamp=[String:WorkFile.Stamp]()
    private var reading=[String:UUID]()
    private var pendingSources=[String:WorkFile]()
    @Published private(set) var missing=Set<String>()
    private var wakeObserver:NSObjectProtocol?
    weak var workWindow:NSWindow?
    init(model:Assistant,store:URL?=nil){
        storage=WorkStore(store ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("桐木/Workspace/records.json"))
        do{
            ledger=try storage.load()
            if storage.recovered {recoveryNotice="已从本机副本恢复工作台"}
        }
        catch{damaged=true;message=error.localizedDescription}
        // Do not surface yesterday's deadlines or use unverified evidence
        // until the first pass has re-read each linked document.
        for (key,link) in ledger.files ?? [:] {
            guard ledger.reports.contains(where:{$0.id==key && $0.project==link.project}) else{continue}
            ledger.suspend(key)
            let source=WorkFile(URL(fileURLWithPath:link.path),parent:link.parent)
            if source.key==key && link.path.hasPrefix("/") {sources[key]=source}
            else{missing.insert(key)}
        }
        pages=model.$pages.sink{[weak self] pages in
            let valid=pages.map{$0.prepared()}.filter{!$0.name.isEmpty}
            let scenes=WorkScene.catalog(valid)
            self?.scenes=scenes
            self?.writing=valid.filter(\.isWriting)+(scenes.contains(.plan) ? [Skill.standardPlan]:[])

        }
    }
    deinit {
        timer?.invalidate()
        if let wakeObserver {NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)}
    }
    func start(){
        guard timer==nil else{return}
        timer=Timer.scheduledTimer(withTimeInterval:6,repeats:true){[weak self] _ in self?.tick()}
        wakeObserver=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didWakeNotification,
            object:nil,queue:.main){[weak self] _ in self?.tick()}
        tick()
    }
    func tick(_ now:Date=Date()){
        guard !polling,!sources.isEmpty else{refreshAlerts(now);return}
        let queue=sources.values.filter{reading[$0.key]==nil}
        guard !queue.isEmpty else{refreshAlerts(now);return}
        polling=true
        let previous=stamp
        // Check every source off the UI thread. A missing or unreadable file
        // must not prevent the remainder of a batch from being refreshed.
        Task{ @MainActor [weak self] in
            for source in queue {
                guard self?.sources[source.key]?.revision==source.revision,self?.reading[source.key]==nil else{continue}
                let result=await Task.detached(priority:.utility){
                    Result{try source.read(after:previous[source.key])}
                }.value
                guard let self,self.sources[source.key]?.revision==source.revision,self.reading[source.key]==nil else{continue}
                switch result {
                case .success(.none):break
                case .success(.some(let copy)):
                    self.receive(copy,source:source,watch:true)
                case .failure:
                    self.suspend(source.key)
                }
            }
            guard let self else{return}
            self.polling=false
            if self.rescan {self.rescan=false;self.tick()}
            else {self.refreshAlerts(now)}
        }
    }
    func waiting(_ task:WorkTodo)->Bool {
        guard task.manual != true,let key=task.source else{return false}
        return !ledger.current(key)
    }
    private func suspend(_ key:String) {
        stamp[key]=nil
        guard missing.insert(key).inserted else{return}
        if ledger.reports.contains(where:{$0.id==key}) {ledger.suspend(key)}
        inputs[key]=nil;notes[key]=nil
        if noteSource?.id==key {noteSource=nil}
        if alert != nil {refreshAlerts()}
    }
    private func receive(_ copy:WorkFile.Snapshot,source:WorkFile,watch:Bool){
        let key=source.key
        if copy.input.partial && ledger.files?[key] != nil {
            suspend(key)
            if !watch {message="文件内容不完整，已暂停复查。请检查原件。"}
            return
        }
        sources[key]=source;stamp[key]=copy.stamp
        missing.remove(key)
        check(copy.input,watch:watch,importing:!watch)
    }
    @discardableResult func change(_ body:(inout WorkLedger)throws->Void)->Bool {
        guard !damaged else{message=WorkLedger.Error.damaged.localizedDescription;return false}
        do{
            var next=ledger
            try body(&next)
            try storage.save(next)
            ledger=next;message=""
            if alert != nil {refreshAlerts(Date())}
            return true
        }catch{message=error.localizedDescription;return false}
    }
    func refreshAlerts(_ now:Date=Date()){
        let due=ledger.todos.filter{task in
            guard !waiting(task),task.needsAlert(now) else{return false}
            // Reveal newly due linked items only after the whole scan.
            if task.manual != true,let key=task.source,sources[key] != nil,
               (polling || reading[key] != nil),task.id != alert?.id {return false}
            return true
        }.sorted{a,b in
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
        guard var task=ledger.todos.first(where:{$0.id==item.id}),!waiting(task),task.needsAlert(now),task.due==item.due else{return}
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
        if !watch {intakeRequest+=1;openedKeys=[input.key]}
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
            guard change({$0.hold(report.id)}) else{suspend(input.key);return}
        }
        if ledger.pendingKeys?.contains(report.id)==true {
            pendingSources[report.id]=sources[report.id]
            releaseSource(report.id)
            message="文件内容与上次归类不同，已暂停比对。请重新选择项目和场景。"
        }else if report.canRecord {
            let oldFile=ledger.files?[report.id]
            if let source=sources[report.id],!input.partial,let project=report.project {
                if next.files==nil {next.files=[:]}
                next.files?[report.id]=ProjectFile(project:project,path:source.url.path,parent:source.parent)
            }
            next.stale?.remove(report.id)
            let modified=next.record(report)
            if modified || next.files?[report.id] != oldFile {
                recorded=change{$0=next}
                if !recorded,sources[report.id] != nil {suspend(report.id);return}
            }else{
                if !ledger.current(report.id) {ledger.stale?.remove(report.id)}
                recorded=true
            }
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
    // A one-off review never changes project rules, reminders or file ownership.
    func checkOnce(_ key:String,scene:String,whole:Bool=false){
        guard var input=inputs[key],!missing.contains(key),scenes.contains(where:{$0.id==scene}),
              let index=inbox.firstIndex(where:{$0.id==key}) else{return}
        if whole && key.hasPrefix("paste:") {input.partial=false}
        var result=WorkReview.inspect(input,scenes:scenes,projects:[],binding:WorkBinding(project:nil,scene:scene))
        result.reason="仅本次核对，不归档"
        inputs[key]=input
        inbox[index]=result
        message=""
    }
    func classify(_ key:String,project:UUID?,scene:String?){
        guard let input=inputs[key] else{message="请重新打开原文件后归类。";return}
        let binding=WorkBinding(project:project,scene:scene)
        let review=WorkReview.inspect(input,scenes:scenes,projects:ledger.projects,binding:binding)
        guard review.project==project else{message=review.reason;return}
        guard change({$0.assign(key,to:binding)}) else{return}
        if let restored=pendingSources.removeValue(forKey:key){sources[key]=restored}
        check(input)
    }
    func dismissUndo(){
        expiry?.cancel();expiry=nil;removals.removeAll();undoTitle="";restoredTitle=""
    }
    private func displayUndo(restored:String=""){
        expiry?.cancel()
        undoTitle=removals.last?.title ?? ""
        restoredTitle=restored
        let timeout=DispatchWorkItem{[weak self] in self?.dismissUndo()}
        expiry=timeout
        DispatchQueue.main.asyncAfter(deadline:.now()+(removals.isEmpty ? 3:30),execute:timeout)
    }
    @discardableResult func undoRemoval()->Bool {
        guard let last=removals.last else{return false}
        do {
            guard try last.action() else{return false}
            removals.removeLast()
            displayUndo(restored:last.title)
            // A scan already in progress holds the pre-undo file revisions.
            if polling {rescan=true}
            else {tick()}
            return true
        }catch{message=error.localizedDescription;return false}
    }
    @discardableResult func removeTask(_ task:WorkTodo)->Bool {
        guard let existing=ledger.todos.first(where:{$0.id==task.id}) else{return false}
        return remove("待办「"+existing.title+"」",keys:[]){$0.removeTask(task)}
    }
    @discardableResult func forget(_ key:String)->Bool{
        guard let report=inbox.first(where:{$0.id==key}) ?? ledger.reports.first(where:{$0.id==key}) else{return false}
        return remove("记录「"+report.title+"」",keys:[key]){$0.forgetReport(key)}
    }
    func removeProject(_ id:UUID)->Bool {
        guard let project=ledger.projects.first(where:{$0.id==id}) else{return false}
        let keys=Set(ledger.reports.filter{$0.project==id}.map(\.id)+inbox.filter{$0.project==id}.map(\.id))
        guard remove("项目「"+project.name+"」",keys:keys,project:project,{$0.remove(id)}) else{return false}
        follow.stop()
        selection=nil
        return true
    }
    private func remove(_ title:String,keys:Set<String>,project:WorkProject?=nil,_ body:(inout WorkLedger)->Void)->Bool {
        let before=ledger
        guard change(body) else{return false}
        let delta=WorkRemoval(before,after:ledger,project:project,keys:keys)
        let unfiled=inbox.filter{keys.contains($0.id)}
        let original=inputs.filter{keys.contains($0.key)}
        let suggestions=notes.filter{keys.contains($0.key)}
        let active=noteSource.flatMap{keys.contains($0.id) ? $0:nil}
        let watched=sources.filter{keys.contains($0.key)}
        let pending=pendingSources.filter{keys.contains($0.key)}
        inbox.removeAll{keys.contains($0.id)}
        if active != nil {noteSource=nil}
        for key in keys {inputs[key]=nil;pendingSources[key]=nil;releaseSource(key);notes[key]=nil}
        let action:()throws->Bool={ [weak self] in
            guard let self else{return false}
            guard keys.allSatisfy({self.inputs[$0]==nil && self.sources[$0]==nil && self.reading[$0]==nil}),
                  !self.inbox.contains(where:{keys.contains($0.id)}) else{throw WorkRemoval.Conflict.changed}
            guard self.change({try delta.restore(&$0)}) else{return false}
            self.inbox.insert(contentsOf:unfiled,at:0)
            self.inputs.merge(original){current,_ in current}
            self.notes.merge(suggestions){current,_ in current}
            if self.noteSource==nil {self.noteSource=active}
            for (key,file) in pending {self.pendingSources[key]=WorkFile(file.url,parent:file.parent)}
            for (key,file) in watched {
                self.sources[key]=WorkFile(file.url,parent:file.parent)
                self.suspend(key)
            }
            for key in delta.files.keys where watched[key]==nil {self.missing.insert(key)}
            if let project,self.selection==nil {self.selection=project.id}
            return true
        }
        let suffix=delta.taskOnly || delta.tasks.isEmpty ? "":"和 "+String(delta.tasks.count)+" 条待办"
        removals.append((title+suffix,action))
        displayUndo()
        return true
    }
    func refresh(_ project:UUID){
        let keys=ledger.reports.filter{$0.project==project}.map(\.id)
        for key in keys {if let input=inputs[key]{check(input,watch:true)}}
    }
    // A report can be open while its source changes in another app.
    // Revalidate the exact file the user saw before using its contents.
    private func verifiedSource(_ key:String)->WorkFile? {
        guard let source=sources[key],reading[key]==nil,
              source.unchanged(since:stamp[key]),!missing.contains(key) else{
            message="原件已变化或暂时不可用，正在重新核对。请稍后再试。"
            tick()
            return nil
        }
        return source
    }
    func revealSource(_ key:String){
        guard let source=verifiedSource(key) else{return}
        NSWorkspace.shared.activateFileViewerSelecting([source.url])
    }
    func suggestedPlanTitle(_ report:WorkReport)->String? {
        guard report.project==nil,!report.reference,!report.partial,
              ledger.bindings[report.id]==nil,ledger.pendingKeys?.contains(report.id) != true,
              let title=report.fields["方法名称"],(3...80).contains(title.count),
              !title.contains(where:{$0.isNewline}),!WorkReview.isMissing(title),
              let input=inputs[report.id],!input.partial,!input.historical,
              inbox.contains(where:{$0.id==report.id && $0.date==report.date}),
              !ledger.projects.contains(where:{WorkReview.clean($0.name)==WorkReview.clean(title)}),
              writing.contains(where:{isPlan(report,with:$0)}) else{return nil}
        let data=WorkReview.entries(input.lines,scenes:scenes)
        guard data["项目编号"]==nil,data["项目号"]==nil,data["项目名称"]==nil,
              WorkReview.planLabels.intersection(data.keys).count>=3 else{return nil}
        return title
    }
    private func isPlan(_ report:WorkReport,with skill:Skill)->Bool {
        let scene=skill.id==Skill.standardPlan.id ? "plan":skill.id.uuidString
        guard report.sceneID==scene,skill.isWriting else{return false}
        // Never transfer approvals or results from a different kind of template.
        let labels=skill.steps.flatMap{$0.writing ?? []}.map{WorkReview.clean($0.label)}
        return labels.count==WorkReview.planLabels.count && Set(labels)==WorkReview.planLabels
    }
    func canDraft(_ report:WorkReport,with skill:Skill)->Bool {
        guard isPlan(report,with:skill),!report.partial,!report.reference,
              ledger.current(report.id),let input=inputs[report.id],!input.historical,!input.partial,
              !missing.contains(report.id) else{return false}
        guard let project=report.project else{return suggestedPlanTitle(report) != nil}
        return report.canRecord && ledger.draft(project,skill.id)==nil &&
            !inbox.contains(where:{$0.id==report.id}) &&
            ledger.reports.contains(where:{$0.id==report.id && $0.project==project && $0.sceneID==report.sceneID}) &&
            report.checked>=2 && report.issues.filter{$0.kind == .absent}.count<report.checked-1
    }
    func planDraft(from report:WorkReport,skill:Skill)->WritingDraft? {
        guard canDraft(report,with:skill),let input=inputs[report.id],
              (inbox.first(where:{$0.id==report.id}) ?? ledger.reports.first(where:{$0.id==report.id}))?.date==report.date else{
            message="记录或草稿已更新，请重新打开。";return nil
        }
        if sources[report.id] != nil && verifiedSource(report.id)==nil {return nil}
        var next=ledger
        let owner:WorkProject
        if let title=suggestedPlanTitle(report) {
            owner=WorkProject(name:title,code:"",suggestedMethod:title)
            do {try next.setProject(owner)}catch{message=error.localizedDescription;return nil}
            next.assign(input.key,to:WorkBinding(project:owner.id,scene:report.sceneID))
        }else if let known=ledger.projects.first(where:{$0.id==report.project}) {owner=known}
        else {message="请核对项目归属。";return nil}
        let checked=WorkReview.inspect(input,scenes:scenes,projects:next.projects,binding:next.bindings[input.key])
        guard checked.project==owner.id,checked.sceneID==report.sceneID,checked.canRecord else{
            message="项目或场景有变化，请重新核对原件。";return nil
        }
        if report.project==nil {
            guard next.record(checked) else{return nil}
            if let file=sources[input.key] {
                if next.files==nil {next.files=[:]}
                next.files?[input.key]=ProjectFile(project:owner.id,path:file.url.path,parent:file.parent)
            }
            guard change({$0=next}) else{return nil}
            inbox.removeAll{$0.id==input.key}
        }
        let draft=WritingDraft(skill:skill,context:(self,owner))
        let data=WorkReview.entries(input.lines,scenes:scenes,extra:owner.rules)
        guard draft.usePlan(data,report:ledger.compared(checked)) else{
            message="没有能直接带入的内容，请先核对原文。";return nil
        }
        selection=owner.id
        return draft
    }
    func sampleText(_ key:String)->String? {inputs[key]?.text}
    func isCurrentReview(_ key:String)->Bool {
        !missing.contains(key) && (ledger.current(key) || (hasInput(key) && inbox.contains{$0.id==key}))
    }
    func hasInput(_ key:String)->Bool {inputs[key] != nil}
    func isFollowing(_ key:String)->Bool {sources[key] != nil}
    private func releaseSource(_ key:String){
        sources[key]=nil;stamp[key]=nil;reading[key]=nil;missing.remove(key)
    }
    func stopFollowing(_ key:String){
        if ledger.files?[key] != nil && !change({$0.files?[key]=nil}) {return}
        releaseSource(key);objectWillChange.send()
        refreshAlerts()
    }
    func readPicture(_ image:CGImage){
        guard !loading else{return}
        loading=true;message=""
        let job=Task.detached(priority:.userInitiated){SkillContext.ocr(image)}
        Task{@MainActor [weak self] in
            let words=await job.value
            guard let self else{return}
            self.receiveText(words,image:true)
            self.finishImport()
        }
    }
    func checkAsDocument(_ key:String){
        guard var input=inputs[key],key.hasPrefix("paste:"),input.partial else{return}
        input.partial=false
        check(input,importing:true)
    }
    private func relocate(_ old:String,source:WorkFile,copy:WorkFile.Snapshot){
        guard missing.contains(old),ledger.files?[old] != nil else{return}
        if source.key==old {receive(copy,source:source,watch:false);return}
        let review=WorkReview.inspect(copy.input,scenes:scenes,projects:ledger.projects)
        var next=ledger
        guard let project=review.project,!inbox.contains(where:{$0.id==source.key}),
              next.relocate(old,to:review,link:ProjectFile(project:project,path:source.url.path,parent:source.parent)) else{
            message="无法确认是同一个项目和文档类型，原关联已保留。";return
        }
        guard change({$0=next}) else{return}
        releaseSource(old)
        inputs[old]=nil;notes[old]=nil
        receive(copy,source:source,watch:false)
    }
    func chooseFiles(replacing key:String?=nil){
        guard !loading,let window=workWindow else{return}
        if let key,!missing.contains(key) {return}
        let panel=NSOpenPanel()
        panel.allowsMultipleSelection=key==nil
        panel.prompt=key==nil ? "核对文件":"重新关联"
        panel.message=key==nil ? "已归档的完整项目文件会在本机记住位置，重启后继续复查。可在记录中停止。"
            : "选择移动后的原件。桐木会先核对项目和文档类型。"
        panel.allowedContentTypes=[.pdf,.image,.plainText,.rtf]+["doc","docx","md","csv"].compactMap{UTType(filenameExtension:$0)}
        panel.beginSheetModal(for:window){[weak self] result in
            if result == .OK {self?.read(panel.urls,replacing:key)}
        }
    }
    // File events can arrive while a paste is still running OCR. Keep every
    // accepted file in order and keep at most one document decoder active.
    func read(_ urls:[URL],replacing:String?=nil){
        guard !urls.isEmpty else{return}
        if !loading {message=""}
        defer {if !loading {finishImport()}}
        if urls.count>20 || (replacing != nil && urls.count != 1) {
            importError(replacing==nil ? "每次最多核对 20 份文档。":"请只选择一份原件。")
            return
        }
        for url in urls {
            guard WorkFile.accepts(url) else{importError("请选择本地文档或截图。");continue}
            let key=WorkInput.fingerprint(url.standardizedFileURL.path)
            guard !batchKeys.contains(key) else{continue}
            guard batchKeys.count<20 else{importError("本次最多核对 20 份文档，请稍后打开其余文件。");break}
            let request=Import(url:url,key:key,replacing:replacing)
            batchKeys.insert(key)
            reading[key]=request.id
            pendingFiles.append(request)
        }
    }
    private func importError(_ text:String){
        if !fileErrors.contains(text) {fileErrors.append(text)}
    }
    private func finishImport(){
        if !message.isEmpty {importError(message)}
        guard !pendingFiles.isEmpty else{
            if !batchResults.isEmpty {
                openedKeys=batchResults
                if openedKeys.count>1 {selection=nil}
            }
            message=fileErrors.joined(separator:"\n")
            fileErrors=[];batchResults=[];batchKeys.removeAll()
            loading=false
            refreshAlerts()
            return
        }
        loading=true;message=""
        let request=pendingFiles.removeFirst()
        let key=request.key
        guard reading[key]==request.id else{finishImport();return}
        let job=Task.detached(priority:.userInitiated){
            let source=WorkFile(request.url)
            return (source,Result{try source.read()})
        }
        Task{@MainActor [weak self] in
            let (source,result)=await job.value
            guard let self else{return}
            defer{self.finishImport()}
            guard self.reading[key]==request.id else{return}
            self.reading[key]=nil
            switch result{
            case .success(.some(let copy)):
                let before=self.intakeRequest
                if let replacing=request.replacing {self.relocate(replacing,source:source,copy:copy)}
                else{self.receive(copy,source:source,watch:false)}
                if self.intakeRequest != before,self.hasInput(key) {self.batchResults.append(key)}
            case .success(.none):break
            case .failure(let error):
                if self.sources[key] != nil {self.suspend(key)}
                self.importError(source.url.lastPathComponent+" · "+error.localizedDescription)
            }
        }
    }
}
