import Foundation

@main
struct WorkspaceTests {
    static func main() throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("work.json")
        defer { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
        var ledger=try WorkLedger.load(url)
        let a=WorkProject(name:"柏木试验",code:"PR-12",rules:[
            WorkCheck(label:"软件版本",source:"送检单第 3 项",advice:"以送检单为准",expected:"v2")
        ])
        let b=WorkProject(name:"海棠评估",code:"PR-123")
        try ledger.setProject(a);try ledger.setProject(b)
        do { try ledger.setProject(WorkProject(name:"其他项目",code:"pr-12"));fatalError() } catch WorkLedger.Error.duplicate {}
        func required(_ fields:[String])->[WorkCheck] {
            fields.map{WorkCheck(label:$0,source:"检查单 · "+$0,advice:"请查看原件")}
        }
        let scenes=[WorkScene.plan,
                    WorkScene(id:"test",name:"测试记录预审",keywords:["测试记录"],checks:required(["产品名称","软件版本","实际结果","证据编号"])),
                    WorkScene(id:"meeting",name:"会议纪要",keywords:[],checks:required(["待办事项","负责人","截止日期"]))]
        func audit(_ title:String,_ body:String,partial:Bool=false) -> WorkReport {
            WorkReview.inspect(WorkInput(key:title,title:title,text:body,partial:partial),scenes:scenes,projects:ledger.projects,binding:ledger.bindings[title])
        }
        let input="**产品名称**：测试设备\n软件版本：v1\n实际结果：通过\n证据编号：待补充"
        let r=audit("PR-12 测试记录",input)
        precondition(r.project==a.id && r.issues.map(\.kind)==[.mismatch,.weak,.empty])
        precondition(r.issues[0].source=="送检单第 3 项" && r.issues[0].line==2)
        precondition(ledger.record(r) && !ledger.record(r))
        let second=audit("PR-123 测试记录",input)
        precondition(second.project==b.id && second.issues.count==2)
        precondition(audit("PR-12 记录","项目编号：PR-123\n"+input).project==nil)
        precondition(audit("PR-123 历史样例",input).canRecord==false)
        let partial=audit("PR-12 测试记录","实际结果：",partial:true)
        precondition(partial.checked==1 && partial.issues[0].kind == .empty)
        precondition(audit("PR-12 测试记录","",partial:true).canRecord==false)
        precondition(audit("文字","负责人：小明").sceneID=="")
        precondition(audit("PR-12","方法名称：方法甲\n需求与缺口：现状\n适用范围：").sceneID=="plan")
        let unknown=audit("计划书","方法名称：方法甲\n适用范围：范围")
        precondition(unknown.project==nil && !ledger.record(unknown))
        ledger.assign(unknown.id,to:WorkBinding(project:a.id,scene:"plan"))
        let first=audit("计划书","方法名称：方法甲\n适用范围：范围")
        precondition(first.project==a.id && ledger.record(first))
        precondition(audit("计划书","项目编号：PR-123\n方法名称：另一项目").project==nil)
        let other=audit("PR-123 方法开发计划书","方法名称：方法乙")
        precondition(ledger.record(other))
        precondition(!ledger.compared(first).issues.contains{$0.kind == .conflict})
        let variant=audit("PR-12 方法开发计划书","| 方法名称 | 方法丙 |")
        precondition(ledger.record(variant))
        precondition(ledger.compared(first).issues.contains{$0.kind == .conflict})
        let fixed=audit(variant.title,"方法名称：方法甲")
        precondition(ledger.record(fixed))
        precondition(!ledger.compared(first).issues.contains{$0.kind == .conflict})
        print("PASS 3 scenes, overlapping IDs, reference isolation, corrections, source lines, partial scope, cross-check")
        let minutes=audit("会议纪要","项目名称：海棠评估\n负责人：小周\n待办事项：提交材料\n截止日期：2024年10月1日")
        precondition(minutes.project==b.id && ledger.record(minutes))
        precondition(ledger.todos.count==1 && ledger.todos.first!.needsAlert(Date()))
        precondition(WorkLedger.parseDate("2024-02-30")==nil && WorkLedger.parseDate("下周四")==nil)
        try ledger.save(url)
        ledger=try WorkLedger.load(url)
        precondition(ledger.projects==[a,b] && ledger.reports.count==5 && ledger.todos[0].owner=="小周")
        precondition(audit("计划书","方法名称：方法甲").project==a.id)
        var todo=ledger.todos[0];todo.done=true;ledger.changeTask(todo)
        precondition(!ledger.record(minutes) && !ledger.todos[0].needsAlert(Date()))
        ledger.remove(b.id)
        precondition(ledger.todos.isEmpty && !ledger.events.contains{$0.project==b.id})
        try Data("broken".utf8).write(to:url)
        do{ _=try WorkLedger.load(url); fatalError() }catch WorkLedger.Error.damaged{}
        print("PASS persistent projects, tasks, deadlines, no duplicate reminders, corrupt store guard")
    }
}
