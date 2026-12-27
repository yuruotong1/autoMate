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
    func needsAlert(_ now:Date)->Bool { !done && reminded == nil && (snoozedUntil ?? due ?? .distantFuture) <= now }
}

struct WorkEvent: Codable, Identifiable {
    var id=UUID()
    var project:UUID
    var date:Date
    var text:String
    var source:String
}

struct WorkLedger: Codable {
    var projects=[WorkProject]()
    var bindings=[String:WorkBinding]()
    var reports=[WorkReport]()
    var todos=[WorkTodo]()
    var events=[WorkEvent]()
    var pendingKeys:Set<String>?
    var drafts:[String:ProjectDraft]?

    mutating func log(_ project:UUID,_ text:String,source:String="",now:Date=Date()){
        events.insert(WorkEvent(project:project,date:now,text:text,source:source),at:0)
        events=Array(events.prefix(1500))
    }
    mutating func setProject(_ project:WorkProject)throws {
        let normalized=WorkReview.clean(project.name)
        let code=WorkReview.clean(project.code)
        guard normalized.count>=2, normalized.count<=80, code.isEmpty || (2...80).contains(code.count) else{
            throw Error.invalid
        }
        guard !projects.contains(where:{p in p.id != project.id &&
            (WorkReview.clean(p.name)==normalized || (!code.isEmpty && WorkReview.clean(p.code)==code))}) else{throw Error.duplicate}
        if let index=projects.firstIndex(where:{$0.id==project.id}) {
            projects[index]=project
            log(project.id,"更新项目要求")
        }else{
            projects.append(project)
            log(project.id,"开始跟进")
        }
    }
    mutating func remove(_ id:UUID) {
        projects.removeAll{$0.id==id}
        drafts=drafts?.filter{$0.value.project != id}
        reports.removeAll{$0.project==id}
        bindings=bindings.filter{$0.value.project != id}
        todos.removeAll{$0.project==id}
        events.removeAll{$0.project==id}
    }
    mutating func changeTask(_ task:WorkTodo,now:Date=Date()){
        guard projects.contains(where:{$0.id==task.project}), !task.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
        if let index=todos.firstIndex(where:{$0.id==task.id}) {
            guard todos[index].project==task.project, todos[index] != task else{return}
            let old=todos[index]
            todos[index]=task
            let verb = old.done == task.done ? "调整待办" : (task.done ? "完成":"重新跟进")
            log(task.project,verb+" · "+task.title,source:task.evidence,now:now)
        } else {
            todos.append(task)
            log(task.project,"新增待办 · "+task.title,source:task.evidence,now:now)
        }
    }
    mutating func forgetReport(_ key:String){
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
        reports.removeAll{$0.id==key}
        bindings.removeValue(forKey:key)
        pendingKeys=(pendingKeys ?? []).union([key])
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
        guard let project=report.project,!report.reference else{return report}
        var result=report
        for field in ["方法名称","产品名称","软件版本","检测标准","技术依据"] {
            guard let value=report.fields[field],
                  let other=reports.first(where:{ item in
                      guard item.project==project,item.id != report.id,!item.partial,!item.reference,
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
                old.lines==report.lines && old.partial==report.partial && old.title==report.title {return false}
        }
        reports.removeAll{$0.id==report.id}
        reports.insert(report,at:0)
        let result=compared(report)
        log(project,report.scene+" · "+result.summary,source:report.title,now:report.date)
        if !report.partial,let title=report.fields["待办事项"] {
            let raw=report.fields["截止日期"] ?? ""
            let due=Self.parseDate(raw)
            let source=report.id
            let evidence=report.title+" · 第 \(report.lines["待办事项"] ?? 0) 行" +
                (due==nil && !raw.isEmpty ? " · 日期待确认 "+raw:"")
            let previous=todos.first{$0.project==project && $0.source==source && $0.title==title}
            if previous == nil {
                changeTask(WorkTodo(project:project,title:title,due:due,owner:report.fields["负责人"] ?? "",
                                    source:source,evidence:evidence),now:report.date)
            } else if var t=previous,!t.done,t.manual != true {
                if let due,due != t.due {t.due=due;t.reminded=nil;t.snoozedUntil=nil}
                t.owner=report.fields["负责人"] ?? t.owner
                t.evidence=evidence
                changeTask(t,now:report.date)
            }
        }
        return true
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
