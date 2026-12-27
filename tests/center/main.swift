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
    var replaced=foreign
    replaced.text="项目编号：QB-12\n"+foreign.text
    restored.check(replaced,watch:true)
    precondition(!restored.ledger.reports.contains{$0.id==foreign.key})
    let reopened=WorkCenter(model:model,store:file)
    reopened.check(replaced)
    precondition(reopened.inbox.count==1 && reopened.selection==nil)
    reopened.classify(foreign.key,project:b.id,scene:"plan")
    precondition(reopened.selection==b.id && reopened.inbox.isEmpty)
    precondition(reopened.removeProject(b.id) && !reopened.hasInput(foreign.key))
    print("PASS project replacement quarantined across launch and resolved without source leakage")
    print("PASS new scene routing and remembered correction across fresh sessions")
}
try exercise()

func verifyScreen() throws {
    let file=URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("screen.json")
    let model=Assistant()
    model.pages=Skill.samples()
    let center=WorkCenter(model:model,store:file)
    let a=WorkProject(name:"演示设备",code:"AC-11")
    let b=WorkProject(name:"会议项目",code:"AC-112")
    precondition(center.change{try $0.setProject(a);try $0.setProject(b)})
    let forbidden=WorkFollow(center:center,access:{false},front:{fatalError("read without permission")})
    forbidden.start()
    precondition(!forbidden.enabled && forbidden.denied)
    let labels=Set(center.scenes.flatMap(\.checks).map(\.label))
    let split=WorkScreen.arrange([
        ScreenLine(text:"通过",rect:CGRect(x:0.25,y:0.103,width:0.08,height:0.04)),
        ScreenLine(text:"实际结果：",rect:CGRect(x:0.1,y:0.10,width:0.13,height:0.04))
    ],labels:labels)
    precondition(split.count==1 && split[0].text=="实际结果：通过")
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1060,pixelsHigh:630,bitsPerSample:8,
        samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
    NSColor.white.setFill();NSRect(x:0,y:0,width:1060,height:630).fill()
    for (i,line) in ["测试记录","产品名称：测量仪","实际结果：通过","证据编号：待补充"].enumerated(){
        (line as NSString).draw(at:CGPoint(x:90,y:500-110*i),withAttributes:[.font:NSFont.systemFont(ofSize:40),.foregroundColor:NSColor.black])
    }
    NSGraphicsContext.restoreGraphicsState()
    let data=rep.representation(using:.jpeg,properties:[.compressionFactor:0.95])!
    let lines=try WorkScreen.read(data,labels:labels)
    let target=WorkWindow(app:"com.apple.TextEdit",pid:1,id:1,title:"AC-11 测试记录",frame:.zero)
    let result=WorkSnapshot.inspect(target,lines:lines,center:center,binding:nil)
    precondition(result.report.project==a.id && result.report.checked==3 && result.report.issues.map(\.kind)==[.weak,.empty],"\(lines)")
    precondition((0.44...0.55).contains(result.firstBox![1]),"\(result.firstBox!)")
    let other=WorkWindow(app:"com.apple.TextEdit",pid:1,id:1,title:"AC-112 测试记录",frame:.zero)
    precondition(other.key != target.key)
    let wrong=WorkSnapshot.inspect(other,lines:lines,center:center,binding:WorkBinding(project:a.id))
    precondition(wrong.report.project==nil && center.ledger.reports.isEmpty && center.ledger.todos.isEmpty)
    print("PASS Vision OCR and first issue location, split cells, permission denial and cross-window isolation")
    guard CommandLine.arguments.contains("--live"),#available(macOS 14.4,*) else{return}
    _ = NSApplication.shared
    let probe=WindowProbe()
    let window=probe.open()
    window.title="AC-112 会议纪要"
    defer{probe.close()}
    let area=window.frame
    var selected:WorkWindow?=WorkWindow(app:Bundle.main.bundleIdentifier ?? "",pid:ProcessInfo.processInfo.processIdentifier,
        id:CGWindowID(window.windowNumber),title:window.title,frame:CGRect(x:area.minX,y:NSScreen.screens.first!.frame.maxY-area.maxY,width:area.width,height:area.height))
    let follow=WorkFollow(center:center,access:{true},front:{selected})
    follow.start()
    let limit=Date().addingTimeInterval(12)
    while follow.enabled && follow.snapshot==nil && Date()<limit {RunLoop.main.run(until:Date().addingTimeInterval(0.05))}
    guard let snap=follow.snapshot else{print("FAIL live window",follow.status);exit(1)}

    precondition(snap.report.project==b.id && snap.report.issues.contains{$0.field=="负责人"})
    guard let label=window.contentView?.subviews.compactMap({$0 as? NSTextField}).first(where:{$0.stringValue=="负责人："}) else{fatalError()}
    label.stringValue="负责人：小周"
    window.displayIfNeeded()
    wait{follow.snapshot?.report.issues.map(\.field)==["截止日期"]}
    let original=selected!
    window.title="AC-11 会议纪要"
    selected=WorkWindow(app:original.app,pid:original.pid,id:original.id,title:window.title,frame:original.frame)
    follow.poll()
    precondition(follow.snapshot==nil)
    wait{follow.snapshot?.report.project==a.id}
    wait{center.ledger.events.count==3}
    let persisted=try String(contentsOf:file,encoding:.utf8)
    precondition(!persisted.contains("小周") && !persisted.contains("AC-11 会议纪要") && !persisted.contains(probe.code))
    precondition(center.ledger.events.first?.project==a.id)
    print("PASS live edit, revised hints, title switch to overlapping project, no raw OCR or title in storage")
    selected=nil;follow.poll();follow.stop()
    RunLoop.main.run(until:Date().addingTimeInterval(0.8))
    precondition(!follow.enabled && follow.snapshot==nil && center.ledger.events.count==3)
    print("PASS live ScreenCaptureKit stream on own test window, project switch and stop")
}
try verifyScreen()
