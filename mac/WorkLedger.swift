import Foundation

struct WorkTodo: Codable, Identifiable, Equatable {
    var id=UUID()
    var project:UUID
    var title:String
    var due:Date?
    var owner=""
    var done=false
    var source:String?
    var evidence=""
    var manual:Bool?
    var snoozedUntil:Date?
    var reminded:Date?
    static let personal=UUID(uuidString:"00000000-0000-0000-0000-000000000001")!
    var sourceTitle:String?
    var sourceMissing:Bool?
    var early:Date?
    var earlySeen:Date?
    var commandKey:String?
    var created:Date?
    var timeUnclear:Bool?
    static func timeLabel(_ date:Date,now:Date=Date())->String {
        if Calendar.current.isDate(date,equalTo:now,toGranularity:.year) {
            return date.formatted(.dateTime.month().day().hour().minute())
        }
        return date.formatted(.dateTime.year().month().day().hour().minute())
    }
    var nextAlert:Date? {
        guard !done,reminded==nil,sourceMissing != true,let due else{return nil}
        if let snoozedUntil{return snoozedUntil}
        return earlySeen==nil ? early ?? due:due
    }
    func needsAlert(_ now:Date)->Bool { (nextAlert ?? .distantFuture)<=now }
    func isEarly(_ now:Date)->Bool { needsAlert(now) && (due ?? .distantPast)>now }
    mutating func reschedule(_ deadline:Date?,now:Date=Date(),warn:Bool=true) {
        due=deadline;reminded=nil;snoozedUntil=nil;earlySeen=nil;early=nil;timeUnclear=nil
        if warn,let deadline,deadline.timeIntervalSince(now)>1800 {early=deadline.addingTimeInterval(-1800)}
    }
}

struct WorkEvent: Codable, Identifiable {
    var id=UUID()
    var project:UUID
    var date:Date
    var text:String
    var source:String
}

struct ProjectFile:Codable,Equatable {
    let project:UUID
    let path:String
    let parent:String
}

struct WorkLedger: Codable {
    var projects=[WorkProject]()
    var bindings=[String:WorkBinding]()
    var reports=[WorkReport]()
    var todos=[WorkTodo]()
    var events=[WorkEvent]()
    var pendingKeys:Set<String>?
    var drafts:[String:ProjectDraft]?
    var dismissedActions:[String:Set<String>]?
    var files:[String:ProjectFile]?
    var stale:Set<String>?

    func current(_ key:String)->Bool {stale?.contains(key) != true}
    mutating func suspend(_ key:String) {
        if stale==nil {stale=[]}
        stale?.insert(key)
    }
    mutating func disconnect(_ key:String) {
        files?[key]=nil
        stale?.remove(key)
    }

    mutating func log(_ project:UUID,_ text:String,source:String="",now:Date=Date()){
        events.insert(WorkEvent(project:project,date:now,text:text,source:source),at:0)
        events=Array(events.prefix(1500))
    }
    func validateProject(_ project:WorkProject)throws {
        let normalized=WorkReview.clean(project.name)
        let code=WorkReview.clean(project.code)
        guard normalized.count>=2, normalized.count<=80, code.isEmpty || (2...80).contains(code.count) else{
            throw Error.invalid
        }
        guard !projects.contains(where:{p in p.id != project.id &&
            (WorkReview.clean(p.name)==normalized || (!code.isEmpty && WorkReview.clean(p.code)==code))}) else{throw Error.duplicate}
    }
    mutating func setProject(_ project:WorkProject)throws {
        try validateProject(project)
        if let index=projects.firstIndex(where:{$0.id==project.id}) {
            projects[index]=project
            log(project.id,"更新项目要求")
        }else{
            projects.append(project)
            log(project.id,"开始跟进")
        }
    }
    mutating func remove(_ id:UUID) {
        for report in reports where report.project==id {dismissedActions?[report.id]=nil;disconnect(report.id)}
        projects.removeAll{$0.id==id}
        drafts=drafts?.filter{$0.value.project != id}
        reports.removeAll{$0.project==id}
        bindings=bindings.filter{$0.value.project != id}
        todos.removeAll{$0.project==id}
        events.removeAll{$0.project==id}
    }
    mutating func changeTask(_ task:WorkTodo,now:Date=Date()){
        guard task.project==WorkTodo.personal || projects.contains(where:{$0.id==task.project}), !task.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
        if let index=todos.firstIndex(where:{$0.id==task.id}) {
            guard (todos[index].project==task.project || todos[index].source==nil), todos[index] != task else{return}
            let old=todos[index]
            todos[index]=task
            let verb:String
            if old.done != task.done {verb=task.done ? "完成":"重新跟进"}
            else if task.reminded != nil && task.reminded != old.reminded {verb="确认到期提醒"}
            else if task.earlySeen != nil && task.earlySeen != old.earlySeen {verb="到期再提醒"}
            else if task.snoozedUntil != nil && task.snoozedUntil != old.snoozedUntil {verb="推迟提醒"}
            else {verb="调整待办"}
            log(task.project,verb+" · "+task.title,source:task.evidence,now:now)
        } else {
            todos.append(task)
            log(task.project,"新增待办 · "+task.title,source:task.evidence,now:now)
        }
    }
    mutating func removeTask(_ task:WorkTodo){
        guard let i=todos.firstIndex(where:{$0.id==task.id}) else{return}
        let old=todos.remove(at:i)
        if let source=old.source {
            if dismissedActions==nil {dismissedActions=[:]}
            dismissedActions?[source,default:[]].insert(WorkReview.clean(old.sourceTitle ?? old.title))
        }
        log(old.project,"移除待办 · "+old.title)
    }
    mutating func forgetReport(_ key:String){
        disconnect(key)
        dismissedActions?[key]=nil
        pendingKeys?.remove(key)
        bindings.removeValue(forKey:key)
        reports.removeAll{$0.id==key}
        // Preserve manually edited tasks and completed work.
        todos.removeAll{$0.source==key && !$0.done && $0.manual != true}
    }
    // A file replaced in place must stop contributing to comparisons even
    // across relaunch. Keep existing tasks until the user resolves the move.
    mutating func hold(_ key:String){
        guard let old=reports.first(where:{$0.id==key}),let project=old.project else{return}
        disconnect(key)
        reports.removeAll{$0.id==key}
        bindings.removeValue(forKey:key)
        pendingKeys=(pendingKeys ?? []).union([key])
        for i in todos.indices where todos[i].source==key && todos[i].manual != true && !todos[i].done {
            todos[i].sourceMissing=true
        }
        log(project,"归属变化，已暂停比对",source:old.title)
    }
    mutating func assign(_ key:String,to binding:WorkBinding){
        if let old=reports.first(where:{$0.id==key}),old.project != binding.project || old.sceneID != binding.scene{
            forgetReport(key)
            if let p=old.project { log(p,"已移出本项目 · "+old.title) }
        }
        if pendingKeys?.remove(key) != nil {
            todos.removeAll{$0.source==key && $0.project != binding.project && !$0.done && $0.manual != true}
        }
        bindings[key]=binding
    }
    // Compare the latest full documents dynamically. Fixing either side removes
    // the discrepancy without editing the source or assuming which side is right.
    func compared(_ report:WorkReport) -> WorkReport {
        guard let project=report.project,!report.reference,current(report.id) else{return report}
        var result=report
        for field in ["方法名称","产品名称","软件版本","检测标准","技术依据"] {
            guard let value=report.fields[field],
                  let other=reports.first(where:{ item in
                      guard current(item.id),item.project==project,item.id != report.id,!item.partial,!item.reference,
                            let b=item.fields[field] else{return false}
                      return WorkReview.valueKey(b) != WorkReview.valueKey(value)
                  }) else{continue}
            let line=report.lines[field]
            result.issues.append(WorkIssue(field:field,kind:.conflict,line:line,
                message:"同项目文件中的「"+field+"」不一致",
                evidence:"第 \(line ?? 0) 行 · "+value,
                source:other.title+" · 第 \(other.lines[field] ?? 0) 行 · "+(other.fields[field] ?? ""),
                advice:"请对照当前有效的原件确认。"))
        }
        return result
    }
    // An observation never establishes completion, even if the word “通过”
    // occurs in a title, example or task. Only a deliberate check-off closes a task.
    @discardableResult mutating func record(_ report:WorkReport) -> Bool {
        guard report.canRecord,let project=report.project,projects.contains(where:{$0.id==project}) else{return false}
        let old=reports.first{$0.id==report.id}
        if let old {
            guard old.project==project,old.sceneID==report.sceneID else{return false}
            if old.issues==report.issues && old.fields==report.fields && old.checked==report.checked &&
                old.lines==report.lines && old.actions==report.actions && old.partial==report.partial && old.title==report.title {return false}
        }
        reports.removeAll{$0.id==report.id}
        reports.insert(report,at:0)
        let result=compared(report)
        log(project,report.scene+" · "+result.summary,source:report.title,now:report.date)
        if !report.partial {syncTasks(report,project:project)}
        return true
    }
    mutating func syncTasks(_ report:WorkReport,project:UUID){
        let source=report.id
        let actions=report.actions ?? []
        let titles=Set(actions.map{WorkReview.clean($0.title)})
        for i in todos.indices where todos[i].source==source && todos[i].project==project &&
            !todos[i].done && todos[i].manual != true {
            if !titles.contains(WorkReview.clean(todos[i].sourceTitle ?? todos[i].title)),todos[i].sourceMissing != true {
                todos[i].sourceMissing=true
                log(project,"原文已变化，暂停提醒 · "+todos[i].title,source:report.title,now:report.date)
            }
        }
        for action in actions {
            let name=WorkReview.clean(action.title)
            guard dismissedActions?[source]?.contains(name) != true else{continue}
            // A note saved by hand remains independent when the material is
            // later assigned to a project or reviewed as a full document.
            if todos.contains(where:{$0.commandKey==Self.noteKey(source,action)}) {continue}
            let previous=todos.first{$0.project==project && $0.source==source && WorkReview.clean($0.sourceTitle ?? $0.title)==name}
            guard previous?.done != true,previous?.manual != true else{continue}
            var task=previous ?? WorkTodo(project:project,title:action.title,source:source)
            task.sourceTitle=action.title;task.sourceMissing=nil
            task.owner=action.owner
            let deadline=Self.parseDate(action.deadline)
            if task.due != deadline {task.reschedule(deadline,now:report.date)}
            task.timeUnclear=deadline==nil ? true:nil
            task.evidence=report.title+" · 第 "+String(action.line)+" 行" +
                (deadline==nil && !action.deadline.isEmpty ? " · 日期待确认 "+action.deadline:"")
            changeTask(task,now:report.date)
        }
    }
    static func noteKey(_ source:String,_ action:MeetingAction)->String {
        "note:"+source+"#"+WorkReview.clean(action.title)+"#"+WorkReview.clean(action.owner)
    }
    static func parseDate(_ raw:String)->Date? {
        var s=raw.trimmingCharacters(in:.whitespacesAndNewlines).precomposedStringWithCompatibilityMapping
        for ch in ["年","月","/"] {s=s.replacingOccurrences(of:ch,with:"-")}
        s=s.replacingOccurrences(of:"日",with:"").trimmingCharacters(in:.whitespaces)
        guard s.range(of:"^[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}( [0-9]{1,2}:[0-9]{2})?$",options:.regularExpression) != nil else{return nil}
        if !s.contains(":"){s+=" 17:00"}
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.dateFormat="yyyy-M-d H:mm"
        formatter.isLenient=false
        return formatter.date(from:s)
    }
    enum Error:String,LocalizedError {
        case invalid="请输入 2 至 80 个字符的项目名称。编号可留空，填写时至少 2 个字符。"
        case duplicate="已有同名或同编号项目，请核对。"
        case damaged="项目数据无法读取，已保护原文件。请先恢复备份。"
        var errorDescription:String? {rawValue}
    }
    static func load(_ url:URL)throws -> WorkLedger {
        if !FileManager.default.fileExists(atPath:url.path) {return WorkLedger()}
        guard let data=try? Data(contentsOf:url),let state=try? JSONDecoder().decode(Self.self,from:data)
        else{throw Error.damaged}
        return state
    }
    func save(_ url:URL)throws {
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,
                                                attributes:[.posixPermissions:0o700])
        try JSONEncoder().encode(self).write(to:url,options:.atomic)
    }
}

// Project-scoped writing is stored alongside the project. Shared templates,
// reference files and example answers stay out of the document.
struct ProjectDraft:Codable,Equatable {
    let project:UUID
    let template:UUID
    let chapter:UUID
    let answers:[String:String]
    let completed:Int
    let total:Int
    var filledFrom:[String:String]?
    var key:String {Self.key(project,template)}
    static func key(_ project:UUID,_ template:UUID)->String {project.uuidString+"."+template.uuidString}
}

extension WorkLedger {
    func draft(_ project:UUID,_ template:UUID)->ProjectDraft?{
        drafts?[ProjectDraft.key(project,template)]
    }
    mutating func saveDraft(_ draft:ProjectDraft,name:String,now:Date=Date()) throws{
        guard projects.contains(where:{$0.id==draft.project}) else{throw Error.invalid}
        let old=drafts?[draft.key]
        guard old != draft else{return}
        if drafts==nil {drafts=[:]}
        drafts?[draft.key]=draft
        if old?.completed != draft.completed || old?.total != draft.total {
            log(draft.project,"草稿 · 已写 \(draft.completed) / \(draft.total) 项",source:name,now:now)
        }
    }
}

extension WorkLedger {
    // A moved file is still the same source. Transfer user decisions together
    // with its identity so a completed or dismissed item never reappears.
    mutating func relocate(_ key:String,to report:WorkReport,link:ProjectFile)->Bool {
        let new=report.id
        guard new != key,let i=reports.firstIndex(where:{$0.id==key}),
              !reports.contains(where:{$0.id==new}),bindings[new]==nil,
              pendingKeys?.contains(new) != true,files?[new]==nil,
              !todos.contains(where:{$0.source==new}),dismissedActions?[new]==nil,
              report.canRecord,!report.partial,reports[i].project==report.project,
              reports[i].sceneID==report.sceneID,report.project==link.project else{return false}
        reports[i].id=new
        bindings[new]=bindings.removeValue(forKey:key)
        if let dismissed=dismissedActions?.removeValue(forKey:key) {dismissedActions?[new]=dismissed}
        for j in todos.indices {
            if todos[j].source==key {todos[j].source=new}
            if let token=todos[j].commandKey,token.hasPrefix("note:"+key+"#") {
                todos[j].commandKey="note:"+new+String(token.dropFirst(5+key.count))
            }
        }
        disconnect(key)
        if files==nil {files=[:]}
        files?[new]=link
        _=record(report)
        log(link.project,"已重新关联原件",source:report.title,now:report.date)
        return true
    }
}
