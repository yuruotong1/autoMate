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
    let before=WorkExample(revised:false),after=WorkExample(revised:true)
    precondition(before.report.issues.compactMap(\.line)==[5,6] && after.report.issues.isEmpty)
    precondition(after.report.checked==6 && before.report.reference && !after.report.canRecord)
    precondition(center.inbox.isEmpty && center.ledger.events.count==count)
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
    let savedLedger=try Data(contentsOf:file)
    reopened.checkOnce(foreign.key,scene:"plan")
    let preview=reopened.inbox[0]
    precondition(preview.sceneID=="plan" && preview.project==nil && !preview.canRecord)
    precondition(preview.checked==9 && preview.issues.count==7 && reopened.isCurrentReview(preview.id))
    precondition(!preview.shareSummary.contains("QB-12") && !preview.shareSummary.contains(foreign.title))
    let afterPreview=try Data(contentsOf:file)
    precondition(savedLedger==afterPreview)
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
    let page=WorkWindow(app:"com.apple.Safari",pid:1,id:2,title:"工作台",frame:.zero)
    func evaluate(_ text:String,scene:String?=nil)->WorkReport {
        let lines=(["工作台"]+text.components(separatedBy:"\n")).map{ScreenLine(text:$0,rect:.zero)}
        return WorkSnapshot.inspect(page,lines:lines,center:center,binding:WorkBinding(project:nil,scene:scene)).report
    }
    for (text,field) in [("回归 验证 结果 正常","实际结果"),("请小周尽快提交复核材料","截止日期"),("抽取若干样品重复测量","验证设计")] {
        let report=evaluate(text)
        precondition(report.issues.map(\.field)==[field] && report.issues.first?.line==2,text)
        precondition(report.partial && report.project==nil && report.actions==nil)
    }
    for text in ["回归验证结果正常，实测误差 0.2 ℃","抽取十份样品重复测量三次","请小周周五前尽快提交复核材料","测试记录","示例 回归验证结果正常","回归测试未通过"] {
        precondition(evaluate(text).issues.isEmpty,text)
    }
    precondition(evaluate("回归验证结果正常\n实测偏差 0.2 mm").issues.isEmpty)
    precondition(evaluate("请小周尽快提交复核材料\n截止日期：2027-01-02").issues.isEmpty)
    precondition(evaluate("回归验证结果正常",scene:"plan").issues.isEmpty)
    let minutes="会议纪要\n待办事项：核对报告\n负责人：小张\n待办事项：查找负责人"
    precondition(evaluate(minutes).issues.isEmpty)
    let missing=evaluate(minutes+"\n负责人：").issues.first
    precondition(missing?.field=="负责人" && missing?.line==6 && missing?.message.contains("姓名")==true)
    precondition(evaluate(minutes+"\n负责人：小林").issues.isEmpty)
    precondition(evaluate("测试记录\n证据编号：").issues.first?.message.contains("截图")==true)
    precondition(evaluate("方法开发计划书\n验证设计：").issues.first?.message.contains("重复次数")==true)
    let cases=try JSONDecoder().decode([String:[String]].self,
        from:Data(contentsOf:URL(fileURLWithPath:"tests/live-cases.json")))
    let labelsByScene=["test":"实际结果","meeting":"截止日期","plan":"验证设计","none":""]
    for (scene,pages) in cases {
        for pageText in pages {
            let actual=evaluate(pageText).issues.first?.field ?? ""
            precondition(actual==labelsByScene[scene],"Unexpected suggestion for "+pageText+" / "+actual)
        }
    }
    print("PASS shared Chinese page regression cases")
    precondition(PageAdvice.sensitive("P a s s w o r d") && PageAdvice.sensitive("验 证 码"))
    var selectedPage:WorkWindow?=page
    let browser=WorkFollow(center:center,access:{true},front:{fatalError()},browser:{selectedPage})
    browser.start(web:true)
    precondition(browser.enabled)
    selectedPage=WorkWindow(app:page.app,pid:page.pid,id:page.id,title:"新标签页",frame:.zero)
    browser.poll()
    precondition(!browser.enabled && browser.snapshot==nil)
    print("PASS local page advice across three scenes, corrections, browser title change and stop")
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

    let fields=window.contentView!.subviews.compactMap{$0 as? NSTextField}
    for field in fields {field.stringValue=""}
    label.stringValue="请小周尽快提交复核材料"
    window.displayIfNeeded()
    var activePage:WorkWindow?=WorkWindow(app:original.app,pid:original.pid,id:original.id,title:window.title,frame:original.frame)
    let live=WorkFollow(center:center,access:{true},front:{fatalError()},browser:{activePage})
    live.start(web:true)
    wait{live.snapshot?.report.issues.first?.field=="截止日期"}
    precondition(live.snapshot?.report.issues.first?.source.hasPrefix("本机识别")==true)
    label.stringValue="请小周周五前提交复核材料"
    window.displayIfNeeded()
    wait{live.snapshot?.report.issues.isEmpty==true}
    activePage=nil;live.poll()
    precondition(!live.enabled && live.snapshot==nil && center.ledger.events.count==3)
    print("PASS live screen text to local suggestion, corrected wording and browser stop")
}
try verifyScreen()

func projectDrafts()throws{
    let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
    let file=root.appendingPathComponent("writing.json")
    let model=Assistant()
    model.pages=Skill.samples()
    let center=WorkCenter(model:model,store:file)
    let suite="test.writing."+UUID().uuidString
    let defaults=UserDefaults(suiteName:suite)!
    defer{defaults.removePersistentDomain(forName:suite)}
    let skill=center.writing.first!
    precondition(skill.id==Skill.standardPlan.id && skill.steps.count==3 && skill.isWriting)
    let first=skill.steps[0],field=first.writing!.first!
    let a=WorkProject(name:"标签测试",code:"QA-21",rules:[
        WorkCheck(label:"方法名称",source:"申请表",advice:"",expected:"标签打印清晰度测量")])
    let b=WorkProject(name:"照度测试",code:"QA-210")
    precondition(center.change{try $0.setProject(a);try $0.setProject(b)})
    let shared=WritingDraft(skill:skill,defaults:defaults)
    shared.edit("未归类的原始方法",step:first,field:field)
    let own=WritingDraft(skill:skill,defaults:defaults,context:(center,a))
    precondition(own.text(first,field)=="标签打印清晰度测量" && own.total==9 && own.origin(first,field)=="项目要求")
    precondition(center.ledger.drafts==nil)
    own.edit("样品照度测量",step:first,field:field)
    precondition(own.completed==0 && own.advice(first,field)!.contains("标签打印清晰度测量"))
    own.edit("标签打印清晰度测量",step:first,field:field)
    wait{center.ledger.draft(a.id,skill.id)?.completed==1}
    own.index=1
    let other=WritingDraft(skill:skill,defaults:defaults,context:(center,b))
    precondition(other.text(first,field).isEmpty && other.index==0 && other.requirement(field)==nil)
    other.edit("独立的第二项目方法",step:first,field:field)
    other.flush()
    let restored=WorkCenter(model:model,store:file)
    let previous=WritingDraft(skill:skill,defaults:defaults,context:(restored,a))
    precondition(previous.completed==1 && previous.index==1 && previous.markdown.contains("项目编号：QA-21\n"))
    precondition(!previous.markdown.contains("第二项目") && !previous.markdown.contains("未归类"))
    restored.check(WorkInput(key:"sample1",title:"QA-210 方法开发计划书",text:"方法名称：不同的照度测量"))
    precondition(previous.discrepancy(first,field)==nil)
    restored.check(WorkInput(key:"sample2",title:"QA-21 方法开发计划书",text:"方法名称：不同的清晰度测量"))
    precondition(previous.discrepancy(first,field)?.contains("第 1 行")==true && previous.completed==0)
    precondition(restored.removeProject(a.id))
    previous.flush()
    let remaining=try WorkLedger.load(file)
    precondition(remaining.draft(a.id,skill.id)==nil && remaining.draft(b.id,skill.id) != nil)
    precondition(WritingDraft(skill:skill,defaults:defaults).text(first,field)=="未归类的原始方法")
    print("PASS built-in 9-field plan, scoped drafts, autosave, restart, rules, evidence, export and removal")
}
try projectDrafts()

func taskExperience() throws {
    let file=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true).appendingPathComponent("requests.json")
    let model=Assistant()
    let center=WorkCenter(model:model,store:file)
    let base=Date()
    model.taskRequest={center.captureTask($0,now:base)}
    var feedback=""
    model.showReply={text,_ in feedback=text}
    model.editText("明天下午三点提醒我复核原件");model.send()
    precondition(center.ledger.projects.isEmpty && center.ledger.todos.count==1)
    precondition(feedback.contains("已记下") && center.ledger.todos[0].project==WorkTodo.personal)
    let a=WorkProject(name:"标签项目",code:"QA-12")
    let b=WorkProject(name:"照度项目",code:"QA-123")
    precondition(center.change{try $0.setProject(a);try $0.setProject(b)})
    model.listening=true
    model.voice.hear("十分钟后提醒我")
    model.voice.hear("十分钟后提醒我跟进 QA-123 的回信")
    wait{center.ledger.todos.count==2}
    precondition(model.listening && center.ledger.todos[1].project==b.id && center.ledger.todos[1].due==base.addingTimeInterval(600))
    model.voice.hear("十分钟后提醒我跟进 QA-123 的回信")
    wait{feedback.contains("已经记过")}
    precondition(center.ledger.todos.count==2)
    model.voice.hear("帮我记一下核对 QA-12 和 QA-123 的差异")
    wait{center.ledger.todos.count==3}
    precondition(center.ledger.todos.last!.project==WorkTodo.personal)
    model.voice.hear("停止监听")
    wait{!model.listening}
    precondition(!model.working)
    var stopped=false
    model.endFollowing={stopped=true}
    model.editText("停止观察");model.send()
    precondition(stopped)
    print("PASS typed and continuous simulated speech tasks, idempotent repeats, project ambiguity and stop command")
    var events=[String]()
    center.reminder={item,early,count in events.append("\(item?.title ?? "none")|\(early)|\(count)")}
    var task=WorkTodo(project:a.id,title:"提前检查")
    task.reschedule(base.addingTimeInterval(2000),now:base)
    precondition(center.change{$0.changeTask(task)})
    center.tick(base.addingTimeInterval(199))
    precondition(center.alert==nil)
    center.tick(base.addingTimeInterval(202))
    precondition(center.alert?.id==task.id && center.alertEarly && events.count==1)
    center.tick(base.addingTimeInterval(250))
    precondition(events.count==1)
    center.acknowledge(task,now:base.addingTimeInterval(255))
    let restored=WorkCenter(model:model,store:file)
    restored.tick(base.addingTimeInterval(350))
    precondition(restored.alert==nil)
    restored.tick(base.addingTimeInterval(602))
    precondition(restored.alertCount==1 && !restored.alertEarly)
    restored.acknowledge(restored.alert!,delay:true,now:base.addingTimeInterval(602))
    restored.tick(base.addingTimeInterval(2001))
    precondition(restored.alert?.id==task.id && !restored.alertEarly)
    restored.acknowledge(task,now:base.addingTimeInterval(2001))
    restored.tick(base.addingTimeInterval(4201))
    precondition(restored.alert==nil)
    restored.tick(base.addingTimeInterval(4203))
    precondition(restored.alert?.project==b.id && restored.alertCount==1)
    var current=restored.alert!
    current.done=true
    precondition(restored.change{$0.changeTask(current)})
    precondition(restored.alert==nil)
    let again=WorkCenter(model:model,store:file)
    again.tick(base.addingTimeInterval(4300))
    precondition(again.alert==nil && again.ledger.todos.count==4)
    print("PASS early reminder, due, no repeated alert, snooze, acknowledgement, completion and restart")
}
try taskExperience()

func wordTasks() throws {
    let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
    let model=Assistant()
    model.pages=Skill.samples()
    let center=WorkCenter(model:model,store:root.appendingPathComponent("table.json"))
    let project=WorkProject(name:"测试文档",code:"AC-11")
    precondition(center.change{try $0.setProject(project)})
    center.read([root.appendingPathComponent("AC-11 会议纪要.docx")])
    wait{!center.busy}
    guard let report=center.ledger.reports.first else{fatalError(center.message)}
    precondition(report.issues.isEmpty && report.actions?.count==2 && report.checked==9)
    precondition(center.ledger.todos.map(\.owner)==["王华","陈明"])
    precondition(center.ledger.todos.map(\.due)==["2027-04-18","2027-04-19"].map(WorkLedger.parseDate))
    precondition(center.ledger.todos[1].evidence.contains("第 7 行"))
    print("PASS native Word table, two follow-ups aligned to original rows and source lines")
}
try wordTasks()

func passiveReminder() throws {
    guard CommandLine.arguments.contains("--live") else{return}
    _ = NSApplication.shared
    let file=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true).appendingPathComponent("reminder.json")
    let model=Assistant()
    let center=WorkCenter(model:model,store:file)
    let panel=ReminderPanel()
    center.reminder={task,early,count in
        panel.present(task,early:early,count:count,open:{},delay:{})
    }
    let previous=NSApp.keyWindow
    _=center.captureTask("2秒后提醒我验收桌面提示")
    center.start()
    wait{center.alert != nil}
    let windows=NSApp.windows.filter{$0.isVisible && $0.level == .floating && $0.styleMask.contains(.nonactivatingPanel)}
    precondition(windows.count==1 && NSApp.keyWindow === previous)
    precondition(center.alert?.title=="验收桌面提示" && !center.alertEarly)
    center.acknowledge(center.alert!)
    precondition(!windows[0].isVisible && !center.ledger.todos[0].done)
    print("PASS real timer, visible non-activating reminder with no workspace, dismiss without completing")
}
try passiveReminder()

func intake() throws {
    let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
    let file=root.appendingPathComponent("intake.json")
    let model=Assistant()
    model.pages=Skill.samples()
    let center=WorkCenter(model:model,store:file)
    let board=NSPasteboard.withUniqueName()
    defer{board.releaseGlobally()}
    let minutes="会议纪要\n项目编号：AX-12\n会议时间：今天\n参会人员：小华\n会议议题：复核\n待办事项：补交记录\n负责人：小华\n截止日期：2027-02-01"
    board.setString(minutes,forType:.string)
    center.paste(board)
    precondition(center.ledger.projects.count==1 && center.ledger.todos.count==1)
    let original=center.ledger.projects.first!
    precondition(original.name=="AX-12" && center.selection==original.id)
    center.paste(board)
    precondition(center.ledger.projects.count==1 && center.ledger.todos.count==1)
    let plan=Skill.standardPlan
    let fields=plan.steps.flatMap{$0.writing!}
    let body="方法开发计划书\n项目编号：AX-12\n项目名称：扩项验收\n"+fields.map{$0.label+"：内容示例甲"}.joined(separator:"\n")
    center.receiveText(body)
    let owner=center.ledger.projects[0]
    precondition(owner.name=="扩项验收" && owner.id==original.id && center.ledger.reports.count==2)
    let draft=WritingDraft(skill:plan,context:(center,owner))
    let chapter=plan.steps[0],method=fields[0]
    precondition(draft.text(chapter,method)=="内容示例甲" && draft.origin(chapter,method)?.contains("第 4 行")==true)
    precondition(draft.text(chapter,fields[1]).isEmpty)
    draft.edit("",step:chapter,field:method)
    draft.flush()
    let reopen=WritingDraft(skill:plan,context:(center,owner))
    precondition(reopen.text(chapter,method).isEmpty && reopen.origin(chapter,method)==nil)
    center.receiveText(minutes.replacingOccurrences(of:"AX-12",with:"AX-123"),image:true)
    center.receiveText("项目编号：AX-123\n方法名称：测试记录一\n适用范围：测试仪")
    center.receiveText("历史参考 "+minutes.replacingOccurrences(of:"AX-12",with:"AX-123"))
    center.receiveText(minutes.replacingOccurrences(of:"AX-12",with:"AX-123\n项目编号：AX-124"))
    center.receiveText(minutes.replacingOccurrences(of:"AX-12",with:"AX-123\n项目名称：扩项验收"))
    precondition(center.ledger.projects.count==1 && center.ledger.todos.count==1)
    center.receiveText(minutes.replacingOccurrences(of:"AX-12",with:"AX-123"))
    precondition(center.ledger.projects.count==2 && center.ledger.todos.count==2)
    precondition(center.ledger.todos[1].project != owner.id)
    center.receiveText(minutes.replacingOccurrences(of:"AX-12",with:"AX-_12"))
    center.receiveText("示例 "+minutes.replacingOccurrences(of:"AX-12",with:"AX-199"))
    precondition(center.ledger.projects.count==2 && center.ledger.todos.count==2)
    let restored=try WorkLedger.load(file)
    precondition(restored.projects.count==2 && restored.todos.count==2)
    let isolated=WorkCenter(model:model,store:root.appendingPathComponent("import-test.json"))
    let fileURL=root.appendingPathComponent("AX-12 会议纪要.txt")
    try minutes.write(to:fileURL,atomically:true,encoding:.utf8)
    board.clearContents()
    precondition(board.writeObjects([fileURL as NSURL]))
    isolated.paste(board)
    wait{!isolated.busy}
    precondition(isolated.ledger.projects.count==1 && isolated.ledger.todos.count==1)
    isolated.receiveText(body)
    isolated.receiveText(body.replacingOccurrences(of:"内容示例甲",with:"另一种方法"))
    var project=isolated.ledger.projects[0]
    let conflict=WritingDraft(skill:plan,context:(isolated,project))
    precondition(conflict.text(chapter,method).isEmpty)
    project.rules=[WorkCheck(label:"实际结果",source:"目标",advice:"",expected:"通过")]
    var unsafe=chapter
    let outcome=WritingField(label:"实际结果",prompt:"",example:nil)
    unsafe.writing=[outcome]
    let test=WritingDraft(skill:Skill(name:"记录",steps:[unsafe]),context:(isolated,project))
    precondition(test.text(unsafe,outcome).isEmpty)
    print("PASS file paste without setup, identifier separators, conflicting sources and outcome isolation")
    print("PASS direct paste, project creation and name enrichment, overlap, no sample/OCR promotion, provenance and deliberate blank")
}
try intake()

func personalNotes()throws {
    let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
    let file=root.appendingPathComponent("notes.json")
    let model=Assistant()
    model.pages=Skill.samples()
    let center=WorkCenter(model:model,store:file)
    let sample="""
    会议纪要
    行动项：
    - 小林负责整理日志，2028年3月8日前完成。
    - [ ] 小周：明天核对样品
    - [x] 会议室已预订
    - 不用再回复
    - [ ] 收集照片，截止日期：2028-03-09 14:00
    ## 其他
    - 下次例会
    """
    let lines=WorkMinutes.suggestions(["会议纪要","小林负责核对试验结果","小明不负责订餐","- 已完成审核"])
    precondition(lines.count==1 && lines.first?.title=="核对试验结果")
    center.receiveText(sample)
    let source=center.inbox[0]
    let suggestions=center.suggestedTasks(for:source)
    precondition(suggestions.count==3,"wrong note candidates: "+String(describing:suggestions))
    precondition(suggestions[0].owner=="小林" && suggestions[0].title=="整理日志" && suggestions[0].line==3)
    precondition(suggestions[1].deadline=="" && suggestions[1].title=="明天核对样品")
    precondition(suggestions[2].deadline=="2028-03-09 14:00")
    precondition(center.ledger.projects.isEmpty && center.ledger.todos.isEmpty)
    center.keepNote(source,suggestions[0])
    center.keepNote(source,suggestions[0])
    let due=WorkLedger.parseDate("2028-03-08 17:00")!
    precondition(WorkTodo.timeLabel(due,now:WorkLedger.parseDate("2027-12-30")!).contains("2028"))
    let tasks=try WorkLedger.load(file).todos
    precondition(tasks.count==1 && tasks[0].due==due && tasks[0].project==WorkTodo.personal)
    let fresh=WorkCenter(model:model,store:file)
    fresh.receiveText(sample)
    precondition(fresh.suggestedTasks(for:source).count==2)
    fresh.receiveText("历史样例 "+sample)
    precondition(fresh.noteSource==nil && fresh.noteSummary(source)=="识别到 3 条待办" && fresh.suggestedTasks(for:source).count==2)
    fresh.receiveText(sample,image:true)
    precondition(fresh.noteSource==nil)
    fresh.receiveText("会议纪要\n待办事项：校准仪表\n负责人：小周\n截止日期：2028-03-10")
    let report=fresh.inbox[0]
    precondition(report.partial && fresh.suggestedTasks(for:report).count==1)
    fresh.keepNote(report,fresh.suggestedTasks(for:report)[0])
    let project=WorkProject(name:"仪表复核",code:"TS-17")
    precondition(fresh.change{try $0.setProject(project)})
    fresh.classify(report.id,project:project.id,scene:report.sceneID)
    fresh.checkAsDocument(report.id)
    precondition(fresh.ledger.todos.count==2 && fresh.ledger.reports.count==1 && fresh.noteSource==nil)
    print("PASS ordinary minutes, checklists, partial notes, source, cross-year date, single click and reclassification")
}
try personalNotes()

func continuity() throws {
    let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
    let file=root.appendingPathComponent("continuity.json")
    let model=Assistant()
    model.pages=Skill.samples()
    let url=root.appendingPathComponent("验收会议纪要.txt")
    let other=root.appendingPathComponent("第二份会议纪要.txt")
    let moved=root.appendingPathComponent("归档会议纪要.txt")
    let prior=WorkCenter(model:model,store:file)
    let key=WorkInput.fingerprint(url.path)
    let next=WorkInput.fingerprint(moved.path)
    let base="""
    会议纪要
    项目编号：GH-15
    项目名称：连续跟进验收
    参会人员：小李
    会议时间：2025-02-01
    会议议题：复查记录
    | 待办事项 | 负责人 | 截止日期 |
    | --- | --- | --- |
    | 复查报告 | 小李 | 2025-02-02 |
    | 校准仪表 | 小王 | 2025-02-02 |
    | 发送记录 | 小吴 | 2025-02-02 |
    """
    func write(_ content:String,_ location:URL)throws{
        try Data(content.utf8).write(to:location,options:.atomic)
    }
    try write(base,url)
    prior.read([url])
    wait{!prior.busy}
    precondition(prior.ledger.todos.count==3 && prior.ledger.files?[key]?.path==url.path)
    var done=prior.ledger.todos[1]
    done.done=true
    let removed=prior.ledger.todos[2]
    precondition(prior.change{$0.changeTask(done);$0.removeTask(removed)})
    let deferred=base.replacingOccurrences(of:"2025-02-02",with:"2098-09-09")
    try write(deferred,url)
    let restored=WorkCenter(model:model,store:file)
    var alerts=[String]()
    restored.reminder={task,_,_ in if let task {alerts.append(task.title)}}
    restored.refreshAlerts()
    precondition(alerts.isEmpty && restored.waiting(restored.ledger.todos[0]))
    restored.start()
    wait{!restored.busy}
    precondition(alerts.isEmpty && restored.ledger.todos.count==2 && restored.ledger.todos[1].done)
    precondition(restored.ledger.todos[0].due==WorkLedger.parseDate("2098-09-09") && restored.isFollowing(key))
    precondition(restored.selection==nil && restored.hasInput(key))
    let count=restored.ledger.events.count
    restored.tick()
    wait{!restored.busy}
    precondition(count==restored.ledger.events.count)
    print("PASS restart rechecks rescheduled minutes before alerting, preserves dismissed and completed items")
    try FileManager.default.moveItem(at:url,to:moved)
    restored.tick()
    wait{!restored.busy}
    precondition(restored.missing.contains(key) && !restored.hasInput(key))
    restored.refreshAlerts(WorkLedger.parseDate("2099-01-01")!)
    precondition(alerts.isEmpty)
    var personal=WorkTodo(project:WorkTodo.personal,title:"独立提醒")
    personal.reschedule(WorkLedger.parseDate("2023-01-01"))
    precondition(restored.change{$0.changeTask(personal)})
    restored.tick()
    wait{!restored.busy}
    precondition(alerts==["独立提醒"])
    restored.acknowledge(personal)
    try FileManager.default.createSymbolicLink(at:url,withDestinationURL:moved)
    restored.tick()
    wait{!restored.busy}
    precondition(restored.missing.contains(key) && alerts.count==1)
    try FileManager.default.removeItem(at:url)
    try write(deferred.replacingOccurrences(of:"GH-15",with:"GH-16"),other)
    restored.read([other],replacing:key)
    wait{!restored.busy}
    precondition(restored.missing.contains(key) && restored.ledger.projects.count==1 && !restored.message.isEmpty)
    restored.read([moved],replacing:key)
    wait{!restored.busy}
    precondition(restored.ledger.files?[next]?.path==moved.path && restored.ledger.files?[key]==nil)
    precondition(restored.ledger.todos.count==3 && restored.ledger.todos[1].source==next && restored.ledger.todos[1].done)
    precondition(restored.ledger.dismissedActions?[next]?.count==1 && restored.missing.isEmpty)
    print("PASS missing file suppresses only linked alerts, symlink rejected, safe relocation preserves decisions")
    try write("",moved)
    restored.tick()
    wait{!restored.busy}
    precondition(restored.missing.contains(next))
    try write(base,moved)
    restored.tick()
    wait{!restored.busy}
    precondition(restored.alert?.title=="复查报告" && restored.ledger.todos.count==3 && restored.missing.isEmpty)
    restored.acknowledge(restored.alert!)
    restored.tick()
    restored.stopFollowing(next)
    wait{!restored.busy}
    let cold=WorkCenter(model:model,store:file)
    cold.tick()
    wait{!cold.busy}
    precondition(!cold.isFollowing(next) && cold.ledger.files?.isEmpty==true && !cold.hasInput(next))
    precondition(cold.ledger.todos.count==3 && cold.alert==nil)
    let raw=try String(contentsOf:file,encoding:.utf8)
    precondition(!raw.contains(root.lastPathComponent))
    print("PASS transient empty file recovers, stop during scan stays stopped and removes saved location")
    cold.read([moved]);wait{!cold.busy}
    try write(base.replacingOccurrences(of:"GH-15",with:"GH-16"),moved)
    cold.tick();wait{!cold.busy}
    precondition(cold.ledger.pendingKeys?.contains(next)==true && !cold.isFollowing(next))
    precondition(cold.ledger.files?[next]==nil && cold.ledger.reports.isEmpty && cold.ledger.todos[0].sourceMissing==true)
    print("PASS replacing watched document with another project stops access and isolates reminders")
}
try continuity()

func recovery() throws {
    let dir=URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("restore")
    let file=dir.appendingPathComponent("records.json")
    let mirror=file.appendingPathExtension("recovery")
    let checksum=file.appendingPathExtension("sha256")
    let model=Assistant()
    model.pages=Skill.samples()
    let legacy=WorkProject(name:"恢复测试",code:"RC-35")
    var state=WorkLedger()
    try state.setProject(legacy)
    try state.save(file)
    let center=WorkCenter(model:model,store:file)
    let stale=WorkCenter(model:model,store:file)
    func bytes(_ url:URL)->Data {try! Data(contentsOf:url)}
    precondition(bytes(mirror)==bytes(file))
    let minutes=dir.appendingPathComponent("RC-35 会议纪要.txt")
    let text="""
    会议时间：2027-03-01
    参会人员：小陈
    会议议题：检查
    待办事项：记录复核
    负责人：小陈
    截止日期：2028-03-01
    """
    try Data(text.utf8).write(to:minutes)
    center.read([minutes]);wait{!center.busy}
    let task=center.ledger.todos[0],key=task.source!
    let draft=ProjectDraft(project:legacy.id,template:UUID(),chapter:UUID(),answers:["first":"草稿"],completed:1,total:3)
    precondition(center.change{try $0.saveDraft(draft,name:"测试")})
    precondition(!stale.change{$0.remove(legacy.id)} && !stale.message.isEmpty)
    precondition(bytes(mirror)==bytes(file))
    for path in [file,mirror,checksum] {
        let attrs=try FileManager.default.attributesOfItem(atPath:path.path)
        precondition(attrs[.posixPermissions] as? Int == 0o600)
    }
    let damaged=Data("{".utf8)
    try damaged.write(to:file,options:.atomic)
    precondition(!center.removeProject(legacy.id) && center.undoTitle.isEmpty)
    let restored=WorkCenter(model:model,store:file)
    precondition(restored.storageProblem==nil && !restored.recoveryNotice.isEmpty)
    let preserved=try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)
        .filter{$0.lastPathComponent.hasPrefix("records.json.damaged-")}
    precondition(preserved.count==1 && bytes(preserved[0])==damaged)
    precondition(restored.ledger.drafts?[draft.key]==draft && restored.ledger.todos==[task] && restored.waiting(task))
    restored.tick();wait{!restored.busy}
    precondition(!restored.waiting(task))
    print("PASS legacy import, private files, stale writer rejected, original preserved and verified mirror recovered")
    precondition(restored.removeTask(task))
    try Data(text.replacingOccurrences(of:"2028-03-01",with:"2028-06-12").utf8).write(to:minutes,options:.atomic)
    restored.tick();wait{!restored.busy}
    precondition(restored.ledger.todos.isEmpty)
    let other=WorkTodo(project:WorkTodo.personal,title:"独立待办")
    precondition(restored.change{$0.changeTask(other)})
    precondition(restored.undoRemoval() && !restored.undoRemoval())
    precondition(restored.ledger.todos.count==2 && restored.ledger.todos.contains(other))
    let changed=restored.ledger.todos.first{$0.id==task.id}!
    precondition(changed.due==WorkLedger.parseDate("2028-06-12") && changed.due != task.due)
    precondition(restored.forget(key) && restored.ledger.todos==[other] && !restored.isFollowing(key))
    precondition(restored.undoRemoval() && restored.waiting(changed) && restored.isFollowing(key))
    wait{!restored.busy}
    precondition(!restored.waiting(changed) && restored.ledger.todos.contains(changed),"missing=\(restored.missing) stale=\(String(describing:restored.ledger.stale)) \(restored.message)")
    precondition(restored.removeProject(legacy.id))
    precondition(restored.ledger.todos==[other] && !String(decoding:bytes(mirror),as:UTF8.self).contains("RC-35"))
    var edited=other
    edited.done=true
    precondition(restored.change{$0.changeTask(edited)})
    precondition(restored.undoRemoval() && restored.ledger.todos.contains(edited))
    wait{!restored.busy}
    precondition(restored.ledger.drafts?[draft.key]==draft && restored.ledger.todos.contains(changed))
    precondition(restored.isFollowing(key) && restored.ledger.projects==[legacy])
    print("PASS undo task with changed deadline, undo source and project without reverting unrelated edits")
    precondition(restored.forget(key))
    restored.read([minutes]);wait{!restored.busy}
    precondition(!restored.undoRemoval() && restored.ledger.reports.count==1 && restored.ledger.todos.count==2)
    restored.dismissUndo()
    precondition(restored.removeTask(edited) && restored.undoTitle.contains(edited.title))
    precondition(restored.removeProject(legacy.id) && restored.undoTitle.contains("1 条待办"))
    precondition(restored.undoRemoval() && restored.restoredTitle.contains(legacy.name))
    precondition(restored.undoTitle.contains(edited.title) && restored.undoRemoval())
    wait{!restored.busy}
    precondition(restored.ledger.todos.contains(edited) && restored.undoTitle.isEmpty)
    precondition(restored.removeTask(edited))
    restored.dismissUndo()
    precondition(!restored.undoRemoval() && !restored.ledger.todos.contains(edited))
    print("PASS consecutive named removals and reverse-order undo, explicit dismissal")
    restored.stopFollowing(key)
    try FileManager.default.removeItem(at:file)
    let missing=WorkCenter(model:model,store:file)
    precondition(!missing.recoveryNotice.isEmpty && !missing.isFollowing(key) && missing.ledger.files?.isEmpty==true)
    try damaged.write(to:mirror)
    let repaired=WorkCenter(model:model,store:file)
    precondition(repaired.storageProblem==nil && bytes(mirror)==bytes(file))
    let another=try JSONEncoder().encode(WorkLedger())
    try another.write(to:mirror)
    try damaged.write(to:file)
    let refused=WorkCenter(model:model,store:file)
    precondition(refused.storageProblem != nil && !refused.change{$0.changeTask(other)})
    precondition(bytes(file)==damaged && bytes(mirror)==another)
    print("PASS reimport conflict, no stale links, mirror repair and fail closed on mismatched recovery data")
}
try recovery()

func existingPlan()throws {
    let root=URL(fileURLWithPath:CommandLine.arguments[1])
    let file=root.appendingPathComponent("plan-review.json")
    let model=Assistant()
    model.pages=Skill.samples()
    let center=WorkCenter(model:model,store:file)
    let skill=Skill.standardPlan
    let body="""
    方法开发计划书
    一、方法名称
    试验标签测量方法
    二、需求与缺口
    当前无法复测过渡区。
    缺少各批次数据。
    （三）适用范围
    仅用于纸质标签。
    4. 技术依据：草案 A 版
    5.1 检测参数
    过渡区宽度，单位 mm。
    ## 判定与记录
    记录每次测得的宽度。
    ## 样品与环境
    室温下放置一小时。
    ## 验证设计
    待补充
    ## 证据与交付
    提交原始记录与样品照片。
    ## 其他
    不要复制无关段落
    """
    let source=root.appendingPathComponent("方法开发计划书.md")
    try Data(body.utf8).write(to:source)
    center.read([source]);wait{!center.busy}
    let first=center.inbox[0]
    precondition(center.ledger.projects.isEmpty && center.suggestedPlanTitle(first)=="试验标签测量方法")
    precondition(first.issues.map(\.line)==[17] && center.canDraft(first,with:skill))
    let edited=body.replacingOccurrences(of:"草案 A 版",with:"草案 B 版")
    try Data(edited.utf8).write(to:source,options:.atomic)
    precondition(center.planDraft(from:first,skill:skill)==nil)
    wait{!center.busy}
    let current=center.inbox[0]
    precondition(center.ledger.projects.isEmpty && current.fields["技术依据"]=="草案 B 版")
    let draft=center.planDraft(from:current,skill:skill)!
    let owner=center.ledger.projects[0]
    precondition(draft.completed==8 && draft.copiedCount==8 && draft.initialFocus=="验证设计","\(draft.completed) / \(draft.copiedCount) focus=\(draft.initialFocus ?? "nil")")
    precondition(draft.markdown.contains("当前无法复测过渡区。\n缺少各批次数据。"))
    precondition(!draft.markdown.contains("不要复制") && draft.markdown.contains("草案 B 版"))
    precondition(center.isFollowing(current.id) && center.ledger.files?[current.id]?.project==owner.id)
    let restored=WorkCenter(model:model,store:file)
    restored.tick();wait{!restored.busy}
    precondition(restored.ledger.draft(owner.id,skill.id)?.completed==8)
    precondition(!restored.canDraft(restored.ledger.reports.first!,with:skill))
    restored.receiveText(edited)
    precondition(restored.inbox.first?.project==nil && restored.suggestedPlanTitle(restored.inbox.first!)==nil)
    let renamed=edited.replacingOccurrences(of:"试验标签测量方法",with:"另一个标签测量方法")
    try Data(renamed.utf8).write(to:source,options:.atomic)
    restored.tick();wait{!restored.busy}
    precondition(restored.ledger.pendingKeys?.contains(current.id)==true && !restored.isFollowing(current.id))
    let copy=WorkCenter(model:model,store:root.appendingPathComponent("newplan.json"))
    for bad in ["历史样例 "+body,"项目编号：AD-18\n项目编号：AD-19\n"+body,"项目名称：待确认\n"+body,body+"\n方法名称：另一个方法","方法名称：试验标签测量方法\n适用范围：新的样品"] {
        copy.receiveText(bad)
        precondition(copy.suggestedPlanTitle(copy.inbox.first!)==nil)
    }
    copy.receiveText(body,image:true)
    precondition(copy.suggestedPlanTitle(copy.inbox.first!)==nil && copy.ledger.projects.isEmpty)
    copy.receiveText(body)
    precondition(copy.planDraft(from:copy.inbox.first!,skill:skill)?.completed==8)
    print("PASS explicit no-ID plan start, stale file rejection, duplicate method isolation, paste, reference and OCR exclusions")
}
try existingPlan()

func fileDelivery() throws {
    let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
    let model=Assistant(),store=root.appendingPathComponent("arrival.json")
    let center=WorkCenter(model:model,store:store)
    let first=root.appendingPathComponent("测试记录 初稿 #1.txt")
    let second=root.appendingPathComponent("测试记录 终稿.txt")
    let minutes=root.appendingPathComponent("会议纪要.md")
    let body="项目编号：F-320\n项目名称：自动归类验证\n"
    try (body+(try String(contentsOf:root.appendingPathComponent("record.txt")))).write(to:first,atomically:true,encoding:.utf8)
    try (body+(try String(contentsOf:root.appendingPathComponent("revised.txt")))).write(to:second,atomically:true,encoding:.utf8)
    try (body+"会议时间：上午\n参会人员：小林\n会议议题：审核\n负责人：小林\n截止日期：2038-01-02\n待办事项：交付验证文件\n").write(to:minutes,atomically:true,encoding:.utf8)
    let absent=root.appendingPathComponent("已移动.docx")
    center.read([first,first])
    precondition(center.loading)
    center.read([absent,second])
    center.read([minutes])
    wait{!center.busy}
    func names()->[String]{center.visibleReports(query:"").map(\.title)}
    precondition(center.intakeRequest==3 && center.message.contains("已移动.docx"),center.message)
    precondition(names()==[first,second,minutes].map(\.lastPathComponent),"\(names())")
    precondition(center.ledger.projects.count==1 && center.ledger.todos.count==1)
    let history=center.ledger.events.count, dates=center.ledger.reports.map(\.date)
    center.read([first]);wait{!center.busy}
    precondition(center.message.isEmpty && names().first==first.lastPathComponent)
    precondition(center.ledger.events.count==history && center.ledger.reports.map(\.date)==dates)
    precondition(center.visibleReports(query:"终稿").first?.title==second.lastPathComponent)
    center.clearOpened()
    precondition(names().first==minutes.lastPathComponent)
    center.read([minutes,minutes]);wait{!center.busy}
    precondition(center.ledger.todos.count==1 && center.intakeRequest==5)
    let remote=URL(string:"file://untrusted.invalid"+first.absoluteString.dropFirst(7))!
    center.read([remote,URL(string:"https://example.invalid/a.docx")!,root])
    precondition(!center.loading && center.message.contains("本地") && center.intakeRequest==5)
    center.read(Array(repeating:first,count:21))
    precondition(!center.loading && center.message.contains("20") && center.intakeRequest==5)
    let restored=WorkCenter(model:model,store:store)
    restored.start()
    restored.read([first,minutes])
    wait{!restored.busy}
    precondition(restored.visibleReports(query:"").prefix(2).map(\.title)==[first,minutes].map(\.lastPathComponent))
    precondition(restored.ledger.todos.count==1 && restored.ledger.events.count==history)
    print("PASS rapid file delivery, deduplication, mixed results, reopen order, restart, remote and batch limits")
}
try fileDelivery()
