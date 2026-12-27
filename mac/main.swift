import AppKit
import SwiftUI
import Combine

final class Desk:NSObject,NSApplicationDelegate,NSWindowDelegate{
    var panel:FloatPanel!
    let board=DesktopBoard()
    let reminders=ReminderPanel()
    var editor:NSWindow?
    var writer:NSWindow?
    private var writingDocument:WritingDraft?
    private var writingOwner:WorkProject?
    private var preparedDraft:WritingDraft?
    var status:NSStatusItem!
    var key:HotKey?
    let model=Assistant()
    // Desk is created by the synchronous AppKit entry point on the main thread.
    let updates=MainActor.assumeIsolated {AppUpdates()}
    var home:NSWindow?
    lazy var center=WorkCenter(model:model)
    lazy var book=SkillBook(model:model)
    var sizing:AnyCancellable?
    var installed=false
    private var lastWatch=false
    private var shortcutTime:TimeInterval = -1
    private var showingMenu=false
    private var outsideClick:Any?
    // Finder can send an open event before the floating panel exists.
    private var readyForDocuments=false
    private var openedAtLaunch=false
    func application(_ application:NSApplication,open urls:[URL]){
        guard !urls.isEmpty else{return}
        if readyForDocuments {openWork()} else {openedAtLaunch=true}
        center.read(urls)
    }
    func applicationDidFinishLaunching(_ event:Notification){
        let menu=NSMenu()
        let item=NSMenuItem();menu.addItem(item)
        let appmenu=NSMenu();item.submenu=appmenu
        appmenu.addItem(withTitle:"工作台",action:#selector(openWork),keyEquivalent:"1").target=self
        appmenu.addItem(withTitle:"场景与标准",action:#selector(edit),keyEquivalent:",").target=self
        appmenu.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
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
        panel.delegate=self
        panel.contextMenuAction={ [weak self] in self?.panelMenu(controls:true) }
        board.replyResigned={ [weak self] in self?.checkFocus() }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(frontAppChanged(_:)),
            name:NSWorkspace.didActivateApplicationNotification,object:nil)
        // A passive guide never takes focus from the document. A click in
        // another window (including the practice form) can be its only blur.
        NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]){ [weak self] event in
            if let self,self.model.run != nil,event.window !== self.panel,!self.showingMenu {
                self.shrink()
            }
            return event
        }
        // Persist the initial scene identities once. Imported and edited IDs remain unchanged.
        if UserDefaults.standard.object(forKey:"local-skills-v1")==nil,!model.pages.isEmpty,
           let data=try? JSONEncoder().encode(model.pages) {
            UserDefaults.standard.set(data,forKey:"local-skills-v1")
        }
        model.openWork={ [weak self] in self?.openWork() }
        center.attention={ [weak self] hint in
            guard let self else{return}
            self.model.workHint=hint ?? ""
            self.resize()
        }
        center.follow.changed={ [weak self] active in
            guard let self else{return}
            if active {self.model.stopRun();self.model.compact=true;self.show(passive:true)}
            self.model.following=active
            self.resize()
        }
        center.follow.showWork=model.openWork
        model.taskRequest={ [weak self] in self?.center.captureTask($0) }
        model.endFollowing={ [weak self] in self?.center.follow.stop() }
        model.showTasks={ [weak self] in self?.openTasks() }
        center.reminder={ [weak self] item,early,count in
            guard let self else{return}
            self.reminders.present(item,early:early,count:count,open:{[weak self] in self?.openTasks()},delay:{[weak self] in
                if let item {self?.center.acknowledge(item,delay:true)}
            })
        }
        center.start()
        model.openWriting={ [weak self] skill in self?.writeDocument(skill) }
        model.prepareRun={ [weak self] in
            guard let self else{return}
            self.center.follow.stop()
            self.home?.orderOut(nil)
            self.editor?.orderOut(nil)
            self.writer?.close()
            self.board.clear()
            self.panel.resignKey()
            self.show(passive:true)
        }
        model.revealTarget={ [weak self] target in
            guard let panel=self?.panel,panel.frame.insetBy(dx:-16,dy:-16).intersects(target),
                  let screen=panel.screen?.visibleFrame else{return}
            let frame=panel.frame
            for x in [screen.maxX-frame.width-12,screen.minX+12] {
                let next=CGRect(x:x,y:frame.minY,width:frame.width,height:frame.height)
                if !next.insetBy(dx:-16,dy:-16).intersects(target) {
                    panel.setFrameOrigin(next.origin);return
                }
            }
            let y=target.midY>screen.midY ? screen.minY+12 : screen.maxY-frame.height-12
            panel.setFrameOrigin(NSPoint(x:frame.minX,y:y))
        }
        board.marker=model.marker
        board.closedByUser={ [weak self] in self?.model.answer="" }
        model.showReply={ [weak self] text,anchor in
            guard let self,!self.model.compact else{return}
            self.board.show(text,near:anchor,launcher:self.panel.frame)
        }
        model.annotate={ [weak self] _ in self?.board.start() }
        model.expand={ [weak self] in self?.expand() }
        sizing=model.objectWillChange.receive(on:DispatchQueue.main).sink{[weak self] _ in
            guard let self else{return}
            if self.model.miniSize != self.panel.frame.size || (self.model.observing || self.model.following) != self.lastWatch {self.resize()}
        }
        model.update={ [weak self] in DispatchQueue.main.async{self?.resize()} }
        let shortcut=HotKey(key:.space,modifiers:[.option])
        shortcut.keyDownHandler={ [weak self] in self?.shortcutPressed() }
        key=shortcut
        installed=HotKeysController.hotKeys.values.contains{$0.hotKey===shortcut && $0.carbonEventHotKey != nil}
        NSEvent.addLocalMonitorForEvents(matching:.keyDown){ [weak self] ev in
            guard let self=self else{return ev}
            if ev.keyCode==49 && ev.modifierFlags.intersection([.control,.command,.option,.shift]) == .option &&
                (self.model.run != nil || ev.window===self.panel || ev.window==nil) {
                if !ev.isARepeat {self.shortcutPressed()}
                return nil
            }
            if let home=self.home,ev.window===home,home.attachedSheet==nil,
               ev.modifierFlags.intersection([.command,.control,.shift,.option]) == .command,
               !(home.firstResponder is NSTextView){
                if ev.keyCode==9 {self.center.paste();return nil}
                if ev.keyCode==6,!self.center.undoTitle.isEmpty {self.center.undoRemoval();return nil}
            }
            if ev.window===self.editor,let w=self.editor {
                let mods=ev.modifierFlags.intersection([.command,.control,.option,.shift])
                if mods == .command,ev.keyCode==1 {self.book.flush();return nil}
                let text=w.firstResponder as? NSTextView
                if ev.keyCode==6,text?.hasMarkedText() != true,(text==nil || text is StepTextView) {
                    if mods == .command {self.book.undo();return nil}
                    if mods == [.command,.shift] {self.book.redo();return nil}
                }
            }
            if ev.keyCode==53 && self.model.run != nil {
                if (ev.window?.firstResponder as? NSTextView)?.hasMarkedText()==true {return ev}
                self.model.stopRun();return nil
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
        readyForDocuments=true
        if openedAtLaunch || !UserDefaults.standard.bool(forKey:"seen-workspace-v1") {
            openWork()
            UserDefaults.standard.set(true,forKey:"seen-workspace-v1")
        }
    }
    @objc func openTasks(){
        center.selection=nil
        openWork()
        DispatchQueue.main.async{[weak self] in self?.center.taskListRequest+=1}
    }
    @objc func openWork(){
        reminders.hide()
        shrink()
        if center.alert==nil {model.workHint=""}
        if home==nil {
            let w=NSWindow(contentRect:NSRect(x:0,y:0,width:936,height:635),
                styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
            w.title="桐木 · 工作台";w.isReleasedWhenClosed=false
            w.contentView=NSHostingView(rootView:WorkView(center:center,
                library:{[weak self] in self?.edit()},practice:{[weak self] in self?.demoSkill()},
                launch:{[weak self] id,source in
                    guard let self else{return}
                    let selected=id=="plan" ? Skill.standardPlan : self.model.skills.first{$0.id.uuidString==id}
                    guard let skill=selected else{return}
                    if let source {
                        self.writingDocument?.flush()
                        guard let draft=self.center.planDraft(from:source,skill:skill.prepared()) else{return}
                        self.preparedDraft=draft
                    }
                    self.writingOwner=self.center.ledger.projects.first{$0.id==self.center.selection}
                    defer{self.writingOwner=nil;self.preparedDraft=nil}
                    self.model.launch(skill)
                }))
            w.contentMinSize=NSSize(width:820,height:540)
            w.center();home=w;center.workWindow=w
        }
        if home?.isMiniaturized==true {home?.deminiaturize(nil)}
        NSApp.activate(ignoringOtherApps:true);home?.makeKeyAndOrderFront(nil)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
        if let current=sender.orderedWindows.first(where:{w in
            w.isVisible && (w === home || w === editor || w === writer)
        }) {
            (current.attachedSheet ?? current).makeKeyAndOrderFront(nil)
        }else if model.run != nil || !model.compact {
            expand()
        }else{
            openWork()
        }
        return false
    }
    private func refreshStatus(){
        let observing=model.observing || model.following
        let pending=MainActor.assumeIsolated {updates.hasReminder}
        status.button?.image=observing ? NSImage(systemSymbolName:"eye.fill",accessibilityDescription:"观察中") : Brand.tray
        status.button?.title=pending ? " 有更新":(model.workHint.isEmpty ? "":" •")
        status.button?.toolTip=(installed ? "桐木  ⌥ 空格":"桐木")+(pending ? " · 点击查看更新":"")+(model.following ? " · 正在跟随文档，右键可停止":observing ? " · 正在观察当前显示器，右键可停止":" · 右键菜单")
    }
    func resize(){
        lastWatch=model.observing || model.following
        refreshStatus()
        let passiveGuide=model.run != nil && !model.compact
        if passiveGuide && outsideClick==nil {
            outsideClick=NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]){ [weak self] _ in
                guard let self,self.model.run != nil,!self.showingMenu else{return}
                self.shrink()
            }
        }else if !passiveGuide,let outsideClick {
            NSEvent.removeMonitor(outsideClick);self.outsideClick=nil
        }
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
        if model.run != nil {show(passive:true);return}
        show()
        if reopen && !model.answer.isEmpty {model.showReply?(model.answer,nil)}
        DispatchQueue.main.async { [weak self] in
            guard let self,self.model.run==nil,!self.model.compact,self.panel.isVisible else{return}
            if !self.panel.isKeyWindow {self.panel.makeKeyAndOrderFront(nil)}
            guard !(self.panel.firstResponder is NSTextView) else{return}
            self.panel.selectNextKeyView(nil)
        }
    }
    // Focus changes affect presentation only. Keep the draft, microphone
    // session and current lesson intact until the user explicitly stops them.
    @objc func shrink(){
        guard !model.compact,panel.isVisible else{return}
        model.compact=true
        if !board.drawing {board.dismiss()}
        if panel.isKeyWindow {panel.resignKey()}
        resize()
    }
    private func checkFocus(){
        guard !showingMenu,!model.compact else{return}
        let run=model.run
        DispatchQueue.main.async{ [weak self] in
            guard let self,!self.showingMenu,self.model.run === run,!self.panel.isKeyWindow,
                  !self.board.isReplyWindow(NSApp.keyWindow) else{return}
            self.shrink()
        }
    }
    @objc private func frontAppChanged(_ note:Notification){
        guard let app=note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else{return}
        checkFocus()
    }
    func collapse(){
        model.stopRun();board.clear();model.cancelWindowChoice();model.stopVoice();model.compact=true
        if panel.isKeyWindow {panel.resignKey()}
        show(passive:true)
    }
    func hide(){center.follow.stop();model.stopRun();board.clear();model.cancelWindowChoice();model.stopVoice();model.compact=true;panel.orderOut(nil)}
    private func shortcutPressed(){
        let now=ProcessInfo.processInfo.systemUptime
        guard now-shortcutTime > 0.12 else{return}
        shortcutTime=now
        toggle()
    }
    @objc func toggle(){
        if let run=model.run {
            if run.phase.active {run.pause()}else if run.phase == .paused {run.resume()}else{show(passive:true)}
            return
        }
        if !panel.isVisible || model.compact || !panel.isKeyWindow {expand()}else{collapse()}
    }
    @objc func visibility(){if panel.isVisible {hide()}else{show(passive:true)}}
    private func writeDocument(_ skill:Skill){
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:950,height:660),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        w.title="桐木 · 写作指导";w.isReleasedWhenClosed=false
        w.delegate=self
        let document=preparedDraft ?? WritingDraft(skill:skill,context:writingOwner.map{(center,$0)})
        writingDocument=document
        if let project=writingOwner {w.title=project.name+" · "+skill.name}
        w.contentView=NSHostingView(rootView:WritingView(draft:document,external:{ [weak self] in
            document.flush()
            self?.model.launch(skill,external:true)
        },back:{[weak self] in
            self?.writer?.close()
            self?.openWork()
        }))
        w.contentMinSize=NSSize(width:810,height:540)
        w.center();writer=w
        panel.orderOut(nil)
        NSApp.activate(ignoringOtherApps:true)
        w.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ event:Notification){
        if let writer,event.object as? NSWindow === writer {
            writingDocument?.flush();writingDocument=nil
            self.writer=nil
            model.compact=true;show(passive:true)
        }
    }
    @objc func edit(){
        center.follow.stop();writer?.close();model.stopRun();collapse()
        if editor==nil {
            let w=NSWindow(contentRect:NSRect(x:0,y:0,width:830,height:640),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
            w.title="桐木 · 场景与标准";w.isReleasedWhenClosed=false
            w.delegate=self
            w.contentView=NSHostingView(rootView:LibraryView(model:model,book:book,
                draft:Binding(get:{self.book.draft},set:{self.book.edit($0)})))
            w.center();editor=w
        }
        NSApp.activate(ignoringOtherApps:true);editor?.makeKeyAndOrderFront(nil)
    }
    func windowShouldClose(_ sender:NSWindow)->Bool {sender !== editor || book.flush()}
    func windowDidResignKey(_ notification:Notification){
        guard let window=notification.object as? NSWindow else{return}
        if window === writer {writingDocument?.flush()}
        if window === editor {book.flush()}
        if window === panel {checkFocus()}
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        writingDocument?.flush()
        if editor != nil && !book.flush(){edit();return .terminateCancel}
        return .terminateNow
    }
    @objc func demoSkill(){model.launch(PracticeForm.skill,practice:PracticeForm())}
    @objc func endSkill(){model.stopRun()}
    @objc func startSkill(_ item:NSMenuItem){
        guard model.skills.indices.contains(item.tag) else{return}
        model.launch(model.skills[item.tag])
    }
    @objc func stopFollowing(){center.follow.stop()}
    @objc func endVoice(){model.stopVoice()}
    func actions(controls:Bool)->NSMenu{
        let menu=NSMenu()
        menu.autoenablesItems=false
        func add(_ name:String,_ action:Selector,_ enabled:Bool=true){
            let item=menu.addItem(withTitle:name,action:action,keyEquivalent:"")
            item.target=self;item.isEnabled=enabled
        }
        add("工作台",#selector(openWork))
        menu.items.last?.keyEquivalent="1"
        menu.items.last?.image=NSImage(systemSymbolName:"rectangle.grid.2x2",accessibilityDescription:nil)
        menu.addItem(.separator())
        add("查看待办",#selector(openTasks))
        if center.follow.enabled {add("停止跟随文档",#selector(stopFollowing))}
        if controls {
            if panel.isVisible && !model.compact {add("收起到图标",#selector(shrink))}
            if model.run != nil {add("结束指导",#selector(endSkill))}
            if model.listening {add("停止语音输入",#selector(endVoice))}
            add(panel.isVisible ? "隐藏悬浮窗":"显示悬浮窗",#selector(visibility))
            let skills=menu.addItem(withTitle:"选择场景",action:nil,keyEquivalent:"")
            skills.submenu=actions(controls:false)
            menu.addItem(.separator())
            MainActor.assumeIsolated {updates.addItems(to:menu)}
            menu.addItem(.separator())
            let quit=menu.addItem(withTitle:"退出桐木",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
            quit.target=NSApp
            return menu
        }
        let heading=NSMenuItem.sectionHeader(title:"打开场景")
        menu.addItem(heading)
        for (index,skill) in model.skills.enumerated(){
            let item=menu.addItem(withTitle:String(skill.name.prefix(36)),action:#selector(startSkill(_:)),keyEquivalent:"")
            item.image=NSImage(systemSymbolName:skill.isWriting ? "square.and.pencil":"play.fill",accessibilityDescription:nil)
            item.tag=index;item.target=self
        }
        add(PracticeForm.name,#selector(demoSkill))
        menu.items.last?.image=NSImage(systemSymbolName:"graduationcap",accessibilityDescription:nil)
        menu.addItem(.separator())
        add("场景与标准…",#selector(edit))
        menu.items.last?.keyEquivalent=","
        return menu
    }
    func panelMenu(controls:Bool=false){
        showingMenu=true
        defer{showingMenu=false}
        let menu=actions(controls:controls)
        if !controls {
            menu.addItem(.separator())
            MainActor.assumeIsolated {updates.addItems(to:menu)}
        }
        let limit=panel.screen?.visibleFrame ?? NSScreen.main!.visibleFrame
        let frame=panel.frame
        let x=max(limit.minX+6,min(frame.maxX-menu.size.width,limit.maxX-menu.size.width-6))
        let down=frame.minY-limit.minY,up=limit.maxY-frame.maxY
        let below=down>=menu.size.height+12 || down>=up
        let y=below ? frame.minY-6 : min(limit.maxY-4,frame.maxY+menu.size.height+6)
        menu.popUp(positioning:nil,at:NSPoint(x:x,y:y),in:nil)
    }
    @objc func menuClick(){
        guard NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control)==true else {
            if !MainActor.assumeIsolated({updates.showPendingUpdate()}) {toggle()}
            return
        }
        if let button=status.button{
            showingMenu=true
            defer{showingMenu=false}
            actions(controls:true).popUp(positioning:nil,at:NSPoint(x:0,y:button.bounds.minY),in:button)
        }
    }
    func applicationWillTerminate(_ note:Notification){
        if let outsideClick {NSEvent.removeMonitor(outsideClick)}
        reminders.hide();center.follow.stop();key=nil;model.shutdown();StepClipboard.shared.clean()
    }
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
    var displayed=""
    model.showReply={text,_ in displayed=text}
    model.listening=true;model.compact=false;model.recording=true
    func wait(_ seconds:Double){RunLoop.main.run(until:Date().addingTimeInterval(seconds))}
    if !LocalChecker.hasModel {
        func testCommands() {
            let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer {try? FileManager.default.removeItem(at:dir)}
            let center=WorkCenter(model:model,store:dir.appendingPathComponent("test.json"))
            let now=Date()
            var tasks=0,work=0
            model.taskRequest={center.captureTask($0,now:now)}
            model.showTasks={tasks+=1}
            model.openWork={work+=1}
            func until(_ done:()->Bool) {
                let limit=Date().addingTimeInterval(5)
                while !done() && Date()<limit {wait(0.03)}
                precondition(done() && !model.working)
            }
            model.voice.hear("十分钟后提醒我")
            model.voice.hear("十分钟后提醒我跟进回信")
            until {displayed.contains("已记下")}
            precondition(center.ledger.todos.count==1 && center.ledger.todos.first?.due==now.addingTimeInterval(600))
            model.voice.hear("十分钟后提醒我跟进回信")
            until {displayed.contains("已经记过")}
            model.voice.hear("查看待办")
            until {tasks==1}
            model.voice.hear("打开工作台。")
            until {work==1}
            precondition(model.listening && center.ledger.todos.count==1)
            model.voice.hear("停止监听。")
            until {!model.listening}
            model.listening=true;model.voice.hear("帮我记一下取消的任务");model.stopVoice();wait(1.1)
            precondition(!model.listening && center.ledger.todos.count==1)
            model.shutdown()
        }
        testCommands()
        print("PASS offline simulated voice reminders, duplicate prevention, navigation, stop and cancellation")
        exit(0)
    }
    func answer(_ pattern:String){
        let limit=Date().addingTimeInterval(27)
        while model.working && Date()<limit {wait(0.03)}
        print("answer:",model.answer.prefix(60),model.notice)
        guard !model.working,model.input.isEmpty,model.listening,displayed==model.answer,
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
    print("PASS text replies, pause, second turn, interruption, voice stop and tap cancellation")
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
if CommandLine.arguments.contains("--test-skill-ai") {
    do {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:dir)}
        let file=dir.appendingPathComponent("核对单.md")
        try "参考编号为 8172。".write(to:file,atomically:true,encoding:.utf8)
        let logo=Bundle.main.resourceURL!.appendingPathComponent("logo.png")
        var a=Step(name:"核对编号"),b=Step(name:"准备材料")
        a.attach([file]);b.attach([logo])
        let doc=try SkillContext.read(Skill(name:"材料核对",steps:[a,b]))
        precondition(doc.jpeg != nil && doc.warnings.isEmpty)
        let payload=try doc.payload(question:"第一步的核对单里的参考编号是什么？第二步图片中是什么英文字母？")
        let worker=LocalChecker(requestTimeout:70)
        var done=false
        worker.submit(payload){r in
            print("skill result:",r?.answer ?? "nil")
            precondition(r?.via=="gemma4-vision" && r?.answer?.contains("8172")==true)
            done=true
        }
        while !done {RunLoop.main.run(until:Date().addingTimeInterval(0.05))}
        worker.close()
        let coach=SkillRun(skill:Skill(name:"材料核对",steps:[a,b]),fixture:true)
        let image=MaterialImage.thumbnail(logo,limit:500)!
        coach.start();coach.accept(WindowSampler.jpeg(image)!)
        let limit=Date().addingTimeInterval(80)
        while coach.phase == .thinking && Date()<limit {RunLoop.main.run(until:Date().addingTimeInterval(0.05))}
        print("coach:",coach.hint.prefix(150))
        precondition(coach.phase == .watching && !coach.hint.isEmpty && coach.step==a)
        coach.stop()
        print("PASS reading attached document and image with local AI")
        exit(0)
    }catch{print(error);exit(1)}
}
// Replays two synthetic pages through the packaged OCR service. No screen,
// microphone, user files or system permissions are needed.
if CommandLine.arguments.contains("--test-guidance"){
    func page(_ deadline:String)->Data {
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1000,pixelsHigh:760,bitsPerSample:8,
            samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
        NSColor.white.setFill();NSRect(x:0,y:0,width:1000,height:760).fill()
        let lines=["例会纪要","会议时间：星期一 上午十点","参会人员：小周、小林","会议议题：研究开发进度","负责人：小周","截止日期："+deadline,"待办事项：整理进展报告"]
        for (i,line) in lines.enumerated(){
            (line as NSString).draw(at:CGPoint(x:100,y:630-88*i),withAttributes:[.font:NSFont.systemFont(ofSize:38),.foregroundColor:NSColor.black])
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using:.jpeg,properties:[.compressionFactor:0.95])!
    }
    let lesson=SkillRun(skill:Skill.samples()[1],fixture:true)
    func waitFor(_ condition:()->Bool){
        let end=Date().addingTimeInterval(40)
        while !condition() && Date()<end {RunLoop.main.run(until:Date().addingTimeInterval(0.05))}
        guard condition() else{print("FAIL",lesson.index,lesson.phase,lesson.hint);lesson.stop();exit(1)}
    }
    let missing=page(""),filled=page("五月一日")
    lesson.start();lesson.accept(missing)
    waitFor{lesson.index==1 && lesson.phase == .watching && lesson.hint.contains("截止日期")}
    print("PASS step 1 advanced, step 2 waits",lesson.hint)
    lesson.previous()
    waitFor{lesson.index==0 && lesson.phase == .watching && lesson.hint.contains("已核对")}
    lesson.next();lesson.accept(filled)
    waitFor{lesson.phase == .finished}
    lesson.stop()
    let paused=SkillRun(skill:Skill.samples()[1],fixture:true)
    paused.start();paused.accept(filled);paused.pause()
    RunLoop.main.run(until:Date().addingTimeInterval(1))
    precondition(paused.index==0 && paused.phase == .paused && !paused.capturing)
    paused.stop()
    print("PASS manual review, latest frame, completion, cancellation")
    exit(0)
}
if let flag=CommandLine.arguments.firstIndex(of:"--test-writing"),CommandLine.arguments.indices.contains(flag+1){
    do {
        let url=URL(fileURLWithPath:CommandLine.arguments[flag+1])
        let suite="test.tongmu.writing."+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer{prefs.removePersistentDomain(forName:suite);try? FileManager.default.removeItem(at:folder)}
        let app=Assistant(),original=Skill.samples()
        app.pages=original
        prefs.set(try JSONEncoder().encode(original),forKey:"local-skills-v1")
        let book=SkillBook(model:app,defaults:prefs,root:folder)
        try book.importPackage(SkillImport.load(url))
        let task=book.draft
        precondition(task.isWriting && app.pages==original+[task])
        let draft=WritingDraft(skill:task,defaults:prefs)
        precondition(draft.total>0 && draft.completed==0)
        let step=task.steps[0],field=step.writing![0]
        let initial=draft.markdown
        draft.edit("待补充",step:step,field:field)
        precondition(draft.completed==0)
        draft.edit("本地测试用方法名称",step:step,field:field)
        let review=try SkillContext.read(draft.reviewSkill())
        precondition(review.markdown.contains("本地测试用方法名称") && !review.markdown.contains("attachment:"))
        precondition(review.jpeg==nil && draft.reviewSkill().steps[0].files.isEmpty)
        draft.index=task.steps.count-1
        let reopened=WritingDraft(skill:task,defaults:prefs)
        precondition(reopened.completed==1 && reopened.index==draft.index && reopened.markdown.contains("本地测试用方法名称"))
        draft.edit("",step:step,field:field)
        precondition(draft.markdown==initial)
        let context=try SkillContext.read(task)
        let links=Set(task.steps.flatMap{NotionReference.links(in:$0)}.map(\.url))
        let paths=task.steps.flatMap(\.files)
        precondition(paths.allSatisfy{$0.hasPrefix(folder.path) && FileManager.default.fileExists(atPath:$0)})
        let before=prefs.data(forKey:"local-skills-v1")
        do{try book.importPackage(SkillImport.load(url));exit(1)}catch SkillImport.Failure.duplicate{}
        precondition(prefs.data(forKey:"local-skills-v1")==before)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let doc=folder.appendingPathComponent("copy.docx")
        try reopened.export(.word,to:doc)
        let exported=try WorkInput.file(doc)
        precondition(exported.text.contains("本地测试用方法名称"))
        if reopened.total>1 {precondition(exported.text.contains("待补充"))}
        precondition(!exported.text.contains(folder.path))
        for f in task.steps.flatMap({$0.writing ?? []}) {
            if let example=f.example,example.count>10,!reopened.markdown.contains(example) {
                precondition(!exported.text.contains(example))
            }
        }
        print("PASS Word draft export without examples or local paths")
        let invalid=folder.appendingPathComponent("test.json")
        try #"{"name":"unsafe","steps":[{"name":"test","files":["../bad.md"]}]}"#.write(to:invalid,atomically:true,encoding:.utf8)
        do{_=try SkillImport.load(invalid);exit(1)}catch SkillImport.Failure.files{}
        print("PASS writing import, user drafts, duplicate/traversal protection")
        print("chapters",task.steps.count,"fields",draft.total,"files",paths.count,"links",links.count,"context",context.markdown.count,"warnings",context.warnings.count)
        print("PASS opening local writing guide without requiring capture")
        var opened=false
        app.openWriting={loaded in opened=task==loaded}
        app.launch(task,reader:WindowReader(hasDisplayAccess:{fatalError("unexpected screen access")}))
        precondition(opened && app.run==nil)
        app.launch(task,reader:WindowReader(hasDisplayAccess:{false}),external:true)
        precondition(app.run?.step.id==step.id && app.run?.phase == .screenAccess)
        app.stopRun()
        exit(0)
    }catch{print("FAIL",error.localizedDescription);exit(1)}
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
        var mixed=Step(name:"前面📎后面")
        let pos=NSRange(location:"前面📎".utf16.count,length:0)
        let focus=mixed.insertFiles([url,second],at:0,selection:pos)
        precondition(focus==2 && mixed.paragraphs==["前面📎","","后面"])
        mixed.setParagraph(1,"中间")
        let flow=try Skill(name:"图文",steps:[mixed,Step(name:"下一步")]).prepared().importingFiles(previous:nil,root:temp)
        let copy=try JSONDecoder().decode(Skill.self,from:JSONEncoder().encode(flow))
        precondition(copy==flow && copy.steps[0].paragraphs==["前面📎","中间","后面"])
        let doc=try SkillContext.read(copy)
        let ordered=["前面📎","![logo.png]","中间","[samples.json]","会议纪要检查","后面","下一步"]
        var rest=doc.markdown[...]
        for key in ordered {
            guard let match=rest.range(of:key) else{print("Missing material",key);exit(1)}
            rest=rest[match.upperBound...]
        }
        precondition(doc.jpeg != nil && !doc.markdown.contains(temp.path))
        mixed.removeFile(at:0)
        precondition(mixed.paragraphs==["前面📎\n中间","后面"])
        let missing=try SkillContext.read(Skill(name:"失效",steps:[Step(name:"检查",attachment:temp.appendingPathComponent("missing").path)]))
        precondition(missing.warnings.count==1)
        print("PASS interleaved file insert, reload, local AI context, removal and missing file")
        print("PASS pasteboard items, two images, two files, plain text, save/reload/removal")
    }catch{print("Clipboard test failed",error);exit(1)}
    let deniedRun=SkillRun(skill:Skill.samples()[1],reader:WindowReader(hasDisplayAccess:{false}))
    deniedRun.start()
    precondition(deniedRun.phase == .screenAccess && !deniedRun.capturing)
    deniedRun.next();precondition(deniedRun.index==1 && deniedRun.phase == .screenAccess)
    deniedRun.previous();precondition(deniedRun.index==0)
    deniedRun.stop();deniedRun.resume();precondition(!deniedRun.capturing)
    precondition(Step(name:"点击「新增」").focusLabel=="新增")
    precondition(Step(name:"不要点击「提交」").focusLabel==nil)
    precondition(Step(name:"点击新增按钮").focusLabel=="新增")
    precondition(Step(name:"在「方法编号」输入「FG-017」").focusLabel=="方法编号")
    precondition(Skill.samples().flatMap(\.steps).allSatisfy{$0.focusLabel==nil})
    print("PASS guidance labels, denied access, manual navigation, stop")
    let model=Assistant()
    precondition(model.miniSize==NSSize(width:26,height:26))
    model.listening=true
    precondition(model.miniSize==Assistant.iconSize && model.listening && !model.recording)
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
    do {
        let suite="test.tongmu."+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {prefs.removePersistentDomain(forName:suite);try? FileManager.default.removeItem(at:folder)}
        let test=Assistant(reader:WindowReader(hasDisplayAccess:{false}))
        test.pages=Skill.samples()
        let book=SkillBook(model:test,defaults:prefs,root:folder)
        let first=book.draft
        var page=first
        page.steps[0].instruction="自动保存\n保留内容"
        book.edit(page)
        RunLoop.main.run(until:Date().addingTimeInterval(0.65))
        precondition(!book.dirty && test.pages.first==page)
        page.steps[0].attach([Bundle.main.resourceURL!.appendingPathComponent("logo.png")])
        page.steps.swapAt(0,1)
        book.edit(page)
        book.choose(test.pages[1])
        let saved=test.pages[0]
        precondition(saved.steps[1].files.first?.hasPrefix(folder.path)==true)
        test.pages=try JSONDecoder().decode([Skill].self,from:prefs.data(forKey:"local-skills-v1")!)
        let restored=SkillBook(model:test,defaults:prefs,root:folder)
        restored.undo()
        precondition(restored.draft.steps[0].name=="自动保存" && restored.draft.steps[1].files.isEmpty)
        restored.undo();precondition(restored.draft==first)
        restored.redo();restored.redo();precondition(restored.draft==saved)
        test.launch(saved,reader:WindowReader(hasDisplayAccess:{false}))
        precondition(test.run?.phase == .screenAccess && test.run?.skill==saved && test.run?.index==0)
        test.run?.next();precondition(test.run?.index==1 && test.run?.skill==saved)
        test.shutdown()
        print("PASS autosave, switch, reload, undo, redo, pinned step after denied screen access")
    }catch{print(error);exit(1)}
    var checks=0
    let denied=Assistant(reader:WindowReader(hasDisplayAccess:{checks+=1;return false}))
    denied.listening=true;denied.compact=false
    for _ in 0..<2 {
        denied.voice.submit?("看一下屏幕")
        precondition(denied.notice==Assistant.accessNotice && denied.listening && !denied.working)
    }
    denied.voice.partial?("接着说")
    precondition(checks==2 && denied.transcript=="接着说" && denied.notice.isEmpty)
    denied.shutdown()
    print("PASS denied screen questions leave no pending selection and accept the next utterance")
    print("PASS screen intents and voice display")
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
    // Exercise the native editor under SwiftUI's proposed widths, including
    // the read-through state where the second line used to be clipped.
    do {
        _ = NSApplication.shared
        let sample=skills[1].steps[0].instruction
        for expanded in [false,true] {
            func height(_ text:String,_ width:CGFloat)->CGFloat {
                var step=Step()
                step.instruction=text
                let field=StepEditor(step:.constant(step),index:0,count:1,expanded:expanded,
                    onError:{},toggle:{},grip:AnyGesture(TapGesture()),move:{_ in},remove:{})
                return NSHostingView(rootView:field.frame(width:width)).fittingSize.height
            }
            let single=height("确认会议信息",460)
            precondition(height(sample,460)>=single+16)
            if expanded {precondition(height("确认会议信息\n",460)>=single+16)}
            let long=String(repeating:sample+"。",count:5)
            precondition(height(long,260)>height(long,460))
        }
        print("PASS multiline steps, trailing newline and wrapping at both editor widths")
    }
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
    model.launch(skills[0],reader:WindowReader(hasDisplayAccess:{false}))
    model.run?.next()
    precondition(model.run?.index==1 && model.miniSize==RunPanel.size)
    let lesson=model.run
    model.compact=true
    precondition(model.miniSize==Assistant.iconSize && model.run === lesson)
    model.compact=false
    precondition(model.miniSize==RunPanel.size && model.run?.index==1)
    model.stopRun()
    precondition(model.compact && model.run==nil)
    let launcher=FloatPanel.make(model:model,showMenu:{})
    precondition(!launcher.canBecomeKey)
    model.compact=false
    precondition(launcher.canBecomeKey)
    print("PASS compact launcher never takes the keyboard, expanded input accepts focus")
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
#if FINDER_TEST
installDeliveryProbe(desk)
#endif
application.run()
