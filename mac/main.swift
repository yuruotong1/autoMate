import AppKit
import SwiftUI
import Combine

final class Desk:NSObject,NSApplicationDelegate{
    var panel:FloatPanel!
    let board=DesktopBoard()
    var editor:NSWindow?
    var status:NSStatusItem!
    var key:HotKey?
    let model=Assistant()
    // Desk is created by the synchronous AppKit entry point on the main thread.
    let updates=MainActor.assumeIsolated {AppUpdates()}
    var draft=Skill(),msg="",dirty=false
    var sizing:AnyCancellable?
    var installed=false
    private var lastWatch=false
    private var shortcutTime:TimeInterval = -1
    func applicationDidFinishLaunching(_ event:Notification){
        let menu=NSMenu()
        let item=NSMenuItem();menu.addItem(item)
        let appmenu=NSMenu();item.submenu=appmenu
        appmenu.addItem(withTitle:"技能库",action:#selector(edit),keyEquivalent:",").target=self
        updates.addItems(to:appmenu)
        appmenu.addItem(.separator())
        appmenu.addItem(withTitle:"退出桐木",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let editItem=NSMenuItem();menu.addItem(editItem)
        let em=NSMenu(title:"编辑");editItem.submenu=em
        for (n,a,k) in [("撤销","undo:","z"),("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")] {
            em.addItem(withTitle:n,action:NSSelectorFromString(a),keyEquivalent:k)
        }
        NSApp.mainMenu=menu
        status=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        status.button?.target=self;status.button?.action=#selector(menuClick)
        status.button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
        panel=FloatPanel.make(model:model,showMenu:{[weak self] in self?.panelMenu()})
        board.marker=model.marker
        board.closedByUser={ [weak self] in self?.model.answer="" }
        model.showReply={ [weak self] text,anchor in
            guard let self,!self.model.compact || anchor != nil else{return}
            self.board.show(text,near:anchor,launcher:self.panel.frame)
        }
        model.annotate={ [weak self] _ in self?.board.start() }
        model.expand={ [weak self] in self?.expand() }
        model.fold={ [weak self] in self?.collapse() }
        sizing=model.objectWillChange.receive(on:DispatchQueue.main).sink{[weak self] _ in
            guard let self else{return}
            if self.model.miniSize != self.panel.frame.size || self.model.observing != self.lastWatch {self.resize()}
        }
        model.update={ [weak self] in DispatchQueue.main.async{self?.resize()} }
        let shortcut=HotKey(key:.space,modifiers:[.option])
        shortcut.keyDownHandler={ [weak self] in self?.shortcutPressed() }
        key=shortcut
        installed=HotKeysController.hotKeys.values.contains{$0.hotKey===shortcut && $0.carbonEventHotKey != nil}
        NSEvent.addLocalMonitorForEvents(matching:.keyDown){ [weak self] ev in
            guard let self=self else{return ev}
            if ev.keyCode==49 && ev.modifierFlags.intersection([.control,.command,.option,.shift]) == .option &&
                (ev.window===self.panel || ev.window==nil) {
                if !ev.isARepeat {self.shortcutPressed()}
                return nil
            }
            if ev.keyCode==53 && self.board.drawing {self.board.endDrawing();return nil}
            if ev.keyCode==53 && ev.window===self.panel {
                if (ev.window?.firstResponder as? NSTextView)?.hasMarkedText()==true {return ev}
                if self.model.working {self.model.cancelReply()}else{self.collapse()};return nil
            }
            if ev.modifierFlags.contains(.command) && ev.keyCode==43{self.edit();return nil}
            if ev.window===self.panel && ev.modifierFlags.contains(.command) && ev.keyCode==9 && NSPasteboard.general.availableType(from:[.tiff,.png]) != nil && NSPasteboard.general.string(forType:.string)==nil{self.model.pastePicture();return nil}
            return ev
        }
        if !installed{model.notice="快捷键被占用，请点菜单栏的桐木图标"}
        show(passive:true)
        updates.reminderChanged={ [weak self] in self?.refreshStatus() }
        updates.start()
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{expand();return true}
    private func refreshStatus(){
        let observing=model.observing
        let pending=MainActor.assumeIsolated {updates.hasReminder}
        status.button?.image=observing ? NSImage(systemSymbolName:"eye.fill",accessibilityDescription:"观察中") : Brand.tray
        status.button?.title=pending ? " 有更新":""
        status.button?.toolTip=(installed ? "桐木  ⌥ 空格":"桐木")+(pending ? " · 点击查看更新":"")+(observing ? " · 正在跟随所选窗口，右键可停止":" · 右键菜单")
    }
    func resize(){
        lastWatch=model.observing
        refreshStatus()
        let top=panel.frame.maxY
        let size=model.miniSize
        let limit=(panel.screen ?? NSScreen.main)?.visibleFrame ?? panel.frame
        let origin=NSPoint(x:max(limit.minX,min(panel.frame.midX-size.width/2,limit.maxX-size.width)),y:max(limit.minY,min(top-size.height,limit.maxY-size.height)))
        let target=NSRect(origin:origin,size:size)
        if panel.frame != target {panel.setFrame(target,display:true);panel.invalidateShadow()}
    }
    func show(passive:Bool=false){
        resize()
        if passive {panel.orderFrontRegardless()}else{panel.makeKeyAndOrderFront(nil)}
    }
    func expand(){
        let reopen=model.compact
        model.compact=false
        if reopen && !model.answer.isEmpty {model.showReply?(model.answer,nil)}
        show()
        DispatchQueue.main.async { [weak self] in
            guard let self,!self.model.compact,self.panel.isVisible else{return}
            if !self.panel.isKeyWindow {self.panel.makeKeyAndOrderFront(nil)}
            guard !(self.panel.firstResponder is NSTextView) else{return}
            self.panel.selectNextKeyView(nil)
        }
    }
    func collapse(){
        board.clear();model.cancelWindowChoice();model.stopVoice();model.compact=true
        if panel.isKeyWindow {panel.resignKey()}
        show(passive:true)
    }
    func hide(){board.clear();model.cancelWindowChoice();model.endFollow();model.stopVoice();model.compact=true;panel.orderOut(nil)}
    private func shortcutPressed(){
        let now=ProcessInfo.processInfo.systemUptime
        guard now-shortcutTime > 0.12 else{return}
        shortcutTime=now
        toggle()
    }
    @objc func toggle(){
        if !panel.isVisible || model.compact || !panel.isKeyWindow {expand()}else{collapse()}
    }
    @objc func visibility(){if panel.isVisible {hide()}else{show(passive:true)}}
    @objc func edit(){
        model.endFollow();collapse()
        if editor==nil {
            let w=NSWindow(contentRect:NSRect(x:0,y:0,width:830,height:640),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
            w.title="桐木 · 技能库";w.isReleasedWhenClosed=false
            w.contentView=NSHostingView(rootView:LibraryView(model:model,draft:Binding(get:{self.draft},set:{self.draft=$0;self.model.objectWillChange.send()}),msg:Binding(get:{self.msg},set:{self.msg=$0;self.model.objectWillChange.send()}),dirty:Binding(get:{self.dirty},set:{self.dirty=$0})))
            w.center();editor=w
        }
        NSApp.activate(ignoringOtherApps:true);editor?.makeKeyAndOrderFront(nil)
    }
    @objc func askScreen(){
        let question=model.input
        model.input=""
        model.askWindow(question)
    }
    @objc func draw(){if board.drawing {board.endDrawing()}else{board.start()}}
    @objc func snapshot(){model.checkWindow()}
    @objc func watch(){model.toggleWatch()}
    @objc func startSkill(_ item:NSMenuItem){
        guard model.skills.indices.contains(item.tag) else{return}
        model.start(model.skills[item.tag])
    }
    @objc func pasteImage(){expand();model.pastePicture()}
    @objc func clearConversation(){board.clear();model.stopVoice();model.dismissResult()}
    @objc func voiceInput(){model.dictate()}
    @objc func foldPanel(){collapse()}
    func actions(tray:Bool)->NSMenu{
        let menu=NSMenu()
        menu.autoenablesItems=false
        func add(_ name:String,_ action:Selector,_ enabled:Bool=true){
            let item=menu.addItem(withTitle:name,action:action,keyEquivalent:"")
            item.target=self;item.isEnabled=enabled
        }
        add(model.observing ? "看当前窗口":"看窗口并解释…",#selector(askScreen))
        add(board.drawing ? "退出标注":"桌面画板",#selector(draw))
        if !model.observing {add("检查窗口一次…",#selector(snapshot),!model.working)}
        add(model.observing ? "停止跟随":"跟随窗口 10 分钟…",#selector(watch),!model.working)
        add("粘贴截图",#selector(pasteImage))
        add(model.listening ? "结束语音对话":"连续语音对话",#selector(voiceInput),model.listening || model.input.isEmpty)
        menu.addItem(.separator())
        let target=model.skills.count>3 ? NSMenu():menu
        for (index,skill) in model.skills.enumerated(){
            let item=target.addItem(withTitle:String(skill.name.prefix(30)),action:#selector(startSkill(_:)),keyEquivalent:"")
            item.tag=index;item.target=self
        }
        if target !== menu{
            menu.addItem(withTitle:"选择技能",action:nil,keyEquivalent:"").submenu=target
        }
        add("编辑技能…",#selector(edit))
        menu.addItem(.separator())
        add("清空对话",#selector(clearConversation))
        if !tray && !model.compact {add("收起",#selector(foldPanel))}
        if tray {add(panel.isVisible ? "隐藏助手":"显示助手",#selector(visibility))}
        menu.addItem(.separator())
        MainActor.assumeIsolated {updates.addItems(to:menu)}
        menu.addItem(.separator())
        add("退出桐木",#selector(NSApplication.terminate(_:)))
        menu.items.last?.target=NSApp
        return menu
    }
    func panelMenu(){
        let menu=actions(tray:false)
        let limit=panel.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
        let frame=panel.frame
        let x=max(limit.minX+6,min(frame.maxX-menu.size.width,limit.maxX-menu.size.width-6))
        let down=frame.minY-limit.minY,up=limit.maxY-frame.maxY
        let below=down>=menu.size.height+12 || down>=up
        let y=below ? frame.minY-6 : min(limit.maxY-4,frame.maxY+menu.size.height+6)
        menu.popUp(positioning:nil,at:NSPoint(x:x,y:y),in:nil)
    }
    @objc func menuClick(){
        guard NSApp.currentEvent?.type == .rightMouseUp else {
            if !MainActor.assumeIsolated({updates.showPendingUpdate()}) {toggle()}
            return
        }
        if let button=status.button{
            actions(tray:true).popUp(positioning:nil,at:NSPoint(x:0,y:button.bounds.minY),in:button)
        }
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply{
        if model.savingSkill {
            let alert=NSAlert();alert.messageText="技能正在保存，请稍后再退出或安装更新"
            NSApp.activate(ignoringOtherApps:true);alert.runModal()
            return .terminateCancel
        }
        guard dirty else{return .terminateNow}
        let alert=NSAlert();alert.messageText="技能还有未保存的改动"
        alert.informativeText="退出或安装更新会丢弃这些改动。可以先返回技能库保存。"
        alert.addButton(withTitle:"返回编辑");alert.addButton(withTitle:"放弃并退出")
        NSApp.activate(ignoringOtherApps:true)
        if alert.runModal() == .alertFirstButtonReturn {edit();return .terminateCancel}
        return .terminateNow
    }
    func applicationWillTerminate(_ note:Notification){key=nil;model.shutdown();StepClipboard.shared.clean()}
}
// Exercise real packaged chat from synthetic partials without starting audio.
if CommandLine.arguments.contains("--test-updater"){
    let application=NSApplication.shared
    application.setActivationPolicy(.accessory)
    MainActor.assumeIsolated {AppUpdates().testReleaseConfiguration()}
    exit(0)
}
if CommandLine.arguments.contains("--test-voice"){
    let model=Assistant()
    model.listening=true;model.compact=false;model.recording=true
    func wait(_ seconds:Double){RunLoop.main.run(until:Date().addingTimeInterval(seconds))}
    func answer(_ pattern:String){
        let limit=Date().addingTimeInterval(27)
        while model.working && Date()<limit {wait(0.03)}
        print("answer:",model.answer.prefix(60),model.notice)
        guard !model.working,model.input.isEmpty,model.listening,
              model.answer.range(of:pattern,options:.regularExpression) != nil else{
            print("FAIL expected a local model answer");exit(1)
        }
    }
    model.voice.hear("你");wait(0.45);model.voice.hear("你好");wait(0.6)
    precondition(!model.working && model.transcript=="你好")
    wait(0.5);precondition(model.working || !model.answer.isEmpty)
    answer("你好|您好|嗨")
    model.voice.hear("给我讲个故事");wait(1.0)
    model.voice.hear("一加一等于几");wait(0.15)
    precondition(!model.working && model.answer.isEmpty)
    wait(1);answer("二|2|两")
    model.voice.hear("停止监听。");wait(1.1)
    precondition(!model.listening && !model.working)
    model.listening=true;model.voice.hear("取消前未说完");model.stopVoice();wait(1.1)
    precondition(!model.listening && !model.working && model.answer.isEmpty)
    print("PASS pause, second turn, interruption, voice stop and tap cancellation")
    model.editText("讲一个长故事");model.send()
    precondition(model.working && model.input.isEmpty)
    model.editText("七减二等于几");model.send()
    model.editText("下一次的草稿")
    let until=Date().addingTimeInterval(25)
    while model.working && Date()<until {wait(0.05)}
    precondition(model.input=="下一次的草稿" && model.answer.range(of:"5|五",options:.regularExpression) != nil)
    model.send();model.cancelReply()
    precondition(!model.working && model.input.isEmpty)
    print("PASS immediate second request, preserving edits, cancel")
    model.shutdown();exit(0)
}
if CommandLine.arguments.contains("--test-bridge"){
    do {
        // Isolated AppKit items work without access to the user's pasteboard.
        let clipboard=StepClipboard()
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {clipboard.clean();try? FileManager.default.removeItem(at:temp)}
        let url=Bundle.main.resourceURL!.appendingPathComponent("logo.png")
        let second=Bundle.main.resourceURL!.appendingPathComponent("samples.json")
        let data=try Data(contentsOf:url)
        let image=NSPasteboardItem()
        image.setData(data,forType:.png)
        image.setData(data,forType:.tiff)
        let staged=try clipboard.files(from:[image])+clipboard.files(from:[image])
        precondition(staged.count==2 && staged[0] != staged[1])
        let retained=try Data(contentsOf:staged[0])
        precondition(retained==data)
        let items=[url,second].map{u in
            let f=NSPasteboardItem()
            f.setString(u.absoluteString,forType:.fileURL)
            return f
        }
        let urls=try clipboard.files(from:items)
        var testStep=Step()
        testStep.attach(staged+urls+urls)
        precondition(testStep.files.count==4)
        testStep.instruction="检查记录\n第一行\n第二行"
        let saved=try Skill(name:"样例",steps:[testStep]).importingFiles(previous:nil,root:temp)
        clipboard.clean()
        var loaded=try JSONDecoder().decode(Skill.self,from:JSONEncoder().encode(saved))
        precondition(loaded.steps[0].instruction==testStep.instruction)
        precondition(loaded.steps[0].files.allSatisfy{FileManager.default.fileExists(atPath:$0)})
        loaded.steps[0].files.remove(at:2)
        precondition(loaded.steps[0].files.count==3 && FileManager.default.fileExists(atPath:url.path))
        let plain=NSPasteboardItem()
        plain.setString("测试文字",forType:.string)
        let files=try clipboard.files(from:[plain])
        precondition(files.isEmpty)
        print("PASS pasteboard items, two images, two files, plain text, save/reload/removal")
    }catch{print("Clipboard test failed",error);exit(1)}
    let model=Assistant()
    precondition(model.miniSize==NSSize(width:38,height:38))
    model.listening=true
    precondition(model.miniSize.height==70 && !model.recording)
    model.editText("")
    precondition(model.listening)
    model.listening=false;model.compact=false
    model.answer="你好"
    model.editText("");model.send()
    precondition(model.answer=="你好")
    model.reset()
    let original=model.miniSize
    model.editText("这是一份较长的待检查会议纪要")
    precondition(original==NSSize(width:240,height:36) && model.miniSize==original)
    model.compact=true;model.compact=false
    precondition(!model.input.isEmpty)
    precondition(Assistant.screenIntent("你能看到我的屏幕吗？"))
    precondition(!Assistant.screenIntent("不要看我的屏幕"))
    precondition(!Assistant.screenIntent("你好"))
    precondition(!Assistant.screenIntent("屏幕刷新率是什么意思"))
    precondition(!Assistant.screenIntent("别截屏，别看我的屏幕"))
    precondition(Assistant.screenIntent("看一下我现在的屏幕"))
    precondition(Assistant.captureScope(voice:true,following:true) == .followedWindow)
    precondition(Assistant.captureScope(voice:true,following:false) == .currentDisplay)
    precondition(Assistant.captureScope(voice:false,following:false) == .chooseWindow)
    print("PASS screen intents, voice display, explicit window and follow priority")
    let area=CGRect(x:-1000,y:0,width:1000,height:740)
    let trigger=CGRect(x:-600,y:680,width:240,height:36)
    for x in [-1000,-520,-110] {
        for y in [0,315,675] {
            let rect=CGRect(x:x,y:y,width:105,height:36)
            let frame=DesktopBoard.place(CGSize(width:220,height:62),near:rect,in:area,targets:[rect],launcher:trigger)!
            precondition(area.contains(frame) && !frame.intersects(rect) && !frame.intersects(trigger))
            let (a,b)=AnnotationInk.endpoints(frame,rect)!
            precondition(AnnotationInk.arrow(from:a,to:b).elementCount>3)
        }
    }
    precondition(AnnotationInk.endpoints(trigger,trigger)==nil)
    print("PASS note layout and connectors, nine edge/center cases")
    let skills=Skill.samples()
    var draft=Skill.fresh(skills)
    precondition(draft.steps.count==3 && draft.prepared().steps.isEmpty)
    draft.steps[0].instruction="整理问题\n保留编号"
    precondition(draft.prepared().steps.count==1 && draft.steps[0].desc=="保留编号")
    precondition(Skill.fresh(skills+[draft]).name != draft.name)
    var ordered=draft
    let first=ordered.steps[0],last=ordered.steps[2]
    ordered.reposition(first.id,atGap:3)
    precondition(ordered.steps[2]==first && ordered.steps[1]==last)
    ordered.reposition(first.id,atGap:0)
    precondition(ordered==draft)
    let added=ordered.insertStep(after:first.id)
    precondition(ordered.steps.count==4 && ordered.steps[1].id==added && ordered.steps[3]==last)
    print("PASS drag both directions and insert in gap")
    var previous=skills[0].steps[0]
    previous.instruction="改写步骤"
    precondition(previous.fields==skills[0].steps[0].fields && previous.name=="改写步骤")
    do {
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:temp)}
        let src=Bundle.main.resourceURL!.appendingPathComponent("samples.json")
        let logo=Bundle.main.resourceURL!.appendingPathComponent("logo.png")
        draft.steps[0].attach([src,src,logo])
        let saved=try draft.prepared().importingFiles(previous:nil,root:temp)
        let roundtrip=try JSONDecoder().decode(Skill.self,from:JSONEncoder().encode(saved))
        precondition(roundtrip==saved && saved.steps[0].files.count==2)
        for (index,path) in saved.steps[0].files.enumerated(){
            precondition(FileManager.default.contentsEqual(atPath:path,andPath:[src,logo][index].path))
        }
        print("PASS skill text, blank steps, legacy metadata, local attachment copies and reload")
    }catch{print(error);exit(1)}
    model.start(skills[0])
    model.next()
    precondition(model.step==1 && model.item != nil)
    model.editText("新输入")
    precondition(model.item==nil && model.miniSize==original)
    print("PASS compact, voice layout, fixed width, draft, steps, reset")
    let req:[String:Any]=["text":"会议纪要\n会议时间：今天\n参会人员：甲\n会议议题：设计\n负责人：乙","flows":try! JSONSerialization.jsonObject(with:JSONEncoder().encode(skills))]
    let r=Assistant.request(try! JSONSerialization.data(withJSONObject:req))
    guard r?.key=="截止日期",r?.i==1,r?.at==1 else{print("bridge failed");exit(1)}
    print("PASS packaged bridge",skills.count,r!.key!)
    exit(0)
}
let application=NSApplication.shared
let desk=Desk()
application.setActivationPolicy(.accessory)
application.delegate=desk
application.run()
