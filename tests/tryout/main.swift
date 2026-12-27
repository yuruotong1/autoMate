import Foundation
let folder=URL(fileURLWithPath:CommandLine.arguments[1])
let model=Assistant()
model.pages=Skill.samples()
let center=WorkCenter(model:model,store:folder.appendingPathComponent("sandbox.json"))
let materials=folder.appendingPathComponent("桐木试用材料")
func intake(_ name:String)throws{
    center.read([materials.appendingPathComponent(name)])
    let limit=Date().addingTimeInterval(15)
    while center.busy && Date()<limit {RunLoop.main.run(until:Date().addingTimeInterval(0.04))}
    precondition(!center.busy && center.message.isEmpty,center.message)
}
try intake("日常会议纪要.txt")
precondition(center.noteSummary(center.inbox[0])=="识别到 2 条待办" && center.ledger.todos.isEmpty)
try intake("TM-12 测试记录.txt")
precondition(center.ledger.projects.count==1 && center.ledger.reports.first?.issues.count==2)
try intake("TM-12 第二次会议纪要.md")
precondition(center.ledger.todos.count==2)
try intake("TM-12 方法开发计划书.txt")
let a=center.ledger.projects[0]
let plan=Skill.standardPlan
let draft=WritingDraft(skill:plan,context:(center,a))
precondition(draft.completed==2)
try intake("TM-123 测试记录.txt")
precondition(center.ledger.projects.count==2 && center.ledger.reports.first?.issues.count==0)
precondition(center.ledger.files?.count==4)
try intake("TM-12 会议纪要.txt")
precondition(center.ledger.todos.count==3 && center.ledger.projects.count==2)
var updated=a
updated.rules=[WorkCheck(label:"软件版本",source:"要求",advice:"",expected:"v2.1")]
precondition(center.change{try $0.setProject(updated)})
center.refresh(a.id)
let report=center.ledger.reports.first{$0.project==a.id && $0.title.contains("测试记录")}!
precondition(report.issues.count==3)
print("PASS unzipped trial material sequence: ordinary notes, 2 projects, 2 issues, 3 tasks, 2 sourced fields, 3 issues after rule")
