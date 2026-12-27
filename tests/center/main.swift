import Foundation
import AppKit

func wait(_ condition:()->Bool){
    let limit=Date().addingTimeInterval(20)
    while !condition() && Date()<limit {RunLoop.main.run(until:Date().addingTimeInterval(0.04))}
    precondition(condition(),"timeout")
}

func exercise() throws {
    let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
    let file=root.appendingPathComponent("work.json")
    let source=root.appendingPathComponent("AC-11 测试记录.docx")
    let minutes=root.appendingPathComponent("QB-12 会议纪要.txt")
    let model=Assistant()
    model.pages=Skill.samples()
    let center=WorkCenter(model:model,store:file)
    precondition(center.scenes.count==3)
    let a=WorkProject(name:"演示设备",code:"AC-11")
    let b=WorkProject(name:"会议项目",code:"QB-12")
    precondition(center.change{try $0.setProject(a);try $0.setProject(b)})
    center.read([source,minutes])
    wait{!center.busy}
    precondition(center.message.isEmpty,center.message)
    precondition(center.ledger.reports.count==2)
    let result=center.ledger.reports.first{$0.project==a.id}!
    precondition(result.issues.map(\.field)==["实际结果","证据编号"],"\(result.issues)")
    precondition(center.ledger.todos.count==1 && center.ledger.todos[0].project==b.id)
    print("PASS actual Word OOXML file and minutes imported simultaneously, 2 issues and one dated follow-up")
    center.tick()
    precondition(center.alert?.title=="补交记录")
    center.acknowledge(center.alert!)
    precondition(center.alert==nil)
    let edited=root.appendingPathComponent("updated.docx")
    try Data(contentsOf:edited).write(to:source,options:.atomic)
    center.tick()
    wait{!center.busy}
    precondition(center.ledger.reports.first{$0.project==a.id}!.issues.isEmpty,"issues \(center.ledger.reports.first{$0.project==a.id}!.issues), msg \(center.message)")
    let count=center.ledger.events.count
    center.tick()
    precondition(center.ledger.events.count==count && center.alert==nil)
    let backup=try WorkLedger.load(file)
    precondition(backup.todos.count==1 && backup.todos.first?.reminded != nil)
    print("PASS recheck on document replacement, persistence, due reminder, acknowledgement and deduplication")
    center.loadSample()
    precondition(center.inbox.first?.issues.count==2 && center.ledger.events.count==count)
    let foreign=WorkInput(key:"unbound",title:"临时记录",text:"方法名称：样品测试\n适用范围：样品")
    center.check(foreign)
    center.classify(foreign.key,project:a.id,scene:"plan")
    precondition(center.ledger.reports.contains{$0.id==foreign.key && $0.project==a.id})
    let restored=WorkCenter(model:model,store:file)
    restored.check(foreign)
    precondition(restored.selection==a.id && restored.inbox.isEmpty)
    print("PASS new scene routing and remembered correction across fresh sessions")
}
try exercise()
