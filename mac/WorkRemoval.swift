import Foundation

// Retain only what was removed. A document scan, new task or draft edit
// may have committed between the deletion and the user's undo.
struct WorkRemoval {
    let project:WorkProject?
    let keys:Set<String>
    let tasks:[WorkTodo]
    let records:[WorkReport]
    let events:[WorkEvent]
    let drafts:[String:ProjectDraft]
    let files:[String:ProjectFile]
    let bindings:[String:WorkBinding]
    let dismissed:[String:Set<String>]
    let stale:Set<String>
    let pending:Set<String>
    let taskOnly:Bool
    let taskBinding:WorkBinding?
    let taskWasPending:Bool

    init(_ before:WorkLedger,after:WorkLedger,project:WorkProject?,keys:Set<String>){
        self.project=project
        self.keys=keys
        taskOnly=project==nil && keys.isEmpty
        let current=Set(after.todos.map(\.id))
        tasks=before.todos.filter{!current.contains($0.id)}
        let source=tasks.first?.source
        taskBinding=source.flatMap{before.reports.binding(for:$0)}
        taskWasPending=source.map{before.pendingKeys?.contains($0)==true} ?? false
        records=before.reports.filter{keys.contains($0.id)}
        events=before.events.filter{$0.project==project?.id}
        drafts=(before.drafts ?? [:]).filter{$0.value.project==project?.id}
        files=(before.files ?? [:]).filter{keys.contains($0.key)}
        bindings=before.bindings.filter{after.bindings[$0.key]==nil}
        dismissed=(before.dismissedActions ?? [:]).filter{keys.contains($0.key)}
        stale=(before.stale ?? []).intersection(keys)
        pending=(before.pendingKeys ?? []).intersection(keys)
    }

    enum Conflict:String,LocalizedError {
        case changed="相关内容已重新添加或归属已变化。已保留现在的记录。"
        var errorDescription:String? {rawValue}
    }

    func restore(_ state:inout WorkLedger)throws {
        guard !state.reports.contains(where:{keys.contains($0.id)}),
              keys.isDisjoint(with:state.pendingKeys ?? []),
              bindings.keys.allSatisfy({state.bindings[$0]==nil}),
              keys.allSatisfy({state.bindings[$0]==nil && state.files?[$0]==nil}),
              tasks.allSatisfy({task in
                  !state.todos.contains{$0.id==task.id || (task.commandKey != nil && $0.commandKey==task.commandKey)}
              }) else{throw Conflict.changed}
        if taskOnly,let task=tasks.first {
            if let source=task.source {
                let name=WorkReview.clean(task.sourceTitle ?? task.title)
                guard state.reports.binding(for:source)==taskBinding,
                      (state.pendingKeys?.contains(source)==true)==taskWasPending,
                      state.dismissedActions?[source]?.contains(name)==true else{throw Conflict.changed}
                state.dismissedActions?[source]?.remove(name)
            }
            state.todos.append(task)
            state.log(task.project,"恢复待办 · "+task.title)
            if let report=state.reports.first(where:{$0.id==task.source && $0.project==task.project && !$0.partial}) {
                state.syncTasks(report,project:task.project)
            }
            return
        }
        if let project {
            guard !state.projects.contains(where:{$0.id==project.id}) else{throw Conflict.changed}
            try state.validateProject(project)
            state.projects.append(project)
            state.events=Array((state.events+events).sorted{$0.date>$1.date}.prefix(1500))
        }
        state.todos+=tasks
        state.reports=(state.reports+records).sorted{$0.date>$1.date}
        state.bindings.merge(bindings){old,_ in old}
        if !drafts.isEmpty {state.drafts=(state.drafts ?? [:]).merging(drafts){old,_ in old}}
        if !files.isEmpty {state.files=(state.files ?? [:]).merging(files){old,_ in old}}
        if !dismissed.isEmpty {state.dismissedActions=(state.dismissedActions ?? [:]).merging(dismissed){old,_ in old}}
        if !pending.isEmpty {state.pendingKeys=(state.pendingKeys ?? []).union(pending)}
        for key in stale.union(files.keys) {state.suspend(key)}
    }
}

private extension Array where Element==WorkReport {
    func binding(for key:String)->WorkBinding? {
        guard let report=first(where:{$0.id==key}) else{return nil}
        return WorkBinding(project:report.project,scene:report.sceneID)
    }
}
