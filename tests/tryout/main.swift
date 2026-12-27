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
try intake("TM-12 方法开发计划书.docx")
let a=center.ledger.projects[0]
let plan=Skill.standardPlan
let draft=WritingDraft(skill:plan,context:(center,a))
precondition(draft.completed==2)
let original=center.ledger.reports.first!
let word=materials.appendingPathComponent(original.title)
let untouched=try Data(contentsOf:word)
precondition(original.checked==9 && original.issues.map(\.field)==["验证设计"],"\(original.issues)")
precondition(original.issues[0].line==18 && original.issues[0].evidence.contains("待补充"),"\(original.issues)")
let copy=center.planDraft(from:original,skill:plan)!
precondition(copy.completed==8 && copy.copiedCount==8 && copy.index==2 && copy.initialFocus=="验证设计")
let last=plan.steps[2],missing=last.writing![1]
precondition(copy.text(last,missing).isEmpty && copy.origin(last,last.writing![2])!.contains("第 20 行"))
copy.edit("同一样品重复测量三次，保留每次读数。",step:last,field:missing)
copy.flush()
let reopened=WritingDraft(skill:plan,context:(center,a))
precondition(reopened.completed==9 && reopened.index==2 && reopened.text(last,missing).contains("三次"))
precondition(!center.canDraft(original,with:plan))
let newWord=folder.appendingPathComponent("draft.docx")
let newText=folder.appendingPathComponent("draft.md")
try reopened.export(.word,to:newWord)
try reopened.export(.markdown,to:newText)
let markdown=try String(contentsOf:newText,encoding:.utf8)
precondition(markdown==reopened.markdown)
let roundtrip=try WorkInput.file(newWord)
let parsed=WorkReview.inspect(roundtrip,scenes:center.scenes,projects:center.ledger.projects)
precondition(parsed.project==a.id && parsed.checked==9 && parsed.issues.isEmpty,"\(parsed.issues) \(roundtrip.text)")
precondition(roundtrip.text.contains("同一样品重复测量三次") && !roundtrip.text.contains("待补充"))
let content=WorkReview.entries(roundtrip.lines,scenes:center.scenes)
for step in plan.steps {
    for field in step.writing! {
        precondition(content[field.label]?.first?.value==reopened.text(step,field),"Incorrect export of "+field.label)
    }
}
do{try reopened.export(.word,to:word);fatalError("source overwritten")}catch DraftExportFailure.original{}
print("PASS Word export, reimport of all nine answers and project ID, Markdown export and linked source protection")
let current=try Data(contentsOf:word)
precondition(current==untouched)
print("PASS unzipped Word plan, numbered sections, four-cell project row, one missing answer, 8 copied, 9 saved, source unchanged")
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
