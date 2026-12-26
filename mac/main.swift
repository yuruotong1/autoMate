import AppKit
import SwiftUI
import Combine

final class Desk:NSObject,NSApplicationDelegate{
    var panel:FloatPanel!
    var editor:NSWindow?
    var status:NSStatusItem!
    var key:HotKey?
    let model=Assistant()
    var draft=Skill(),msg="",dirty=false
    var sizing:AnyCancellable?
    var installed=false
    private var shortcutTime:TimeInterval = -1
    func applicationDidFinishLaunching(_ event:Notification){
        let menu=NSMenu()
        let item=NSMenuItem();menu.addItem(item)
        let appmenu=NSMenu();item.submenu=appmenu
        appmenu.addItem(withTitle:"技能库",action:#selector(edit),keyEquivalent:",").target=self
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
        panel=FloatPanel.make(model:model,edit:{[weak self] in self?.edit()})
        model.expand={ [weak self] in self?.expand() }
        model.fold={ [weak self] in self?.collapse() }
        sizing=model.objectWillChange.receive(on:DispatchQueue.main).sink{[weak self] _ in self?.resize()}
        model.update={ [weak self] in DispatchQueue.main.async{self?.resize()} }
        model.reveal={ [weak self] in
            guard let self, self.panel.isVisible,self.editor?.isKeyWindow != true else{return}
            self.model.compact=false
            self.show(passive:true)
        }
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
            if ev.keyCode==53 && ev.window===self.panel {
                if (ev.window?.firstResponder as? NSTextView)?.hasMarkedText()==true {return ev}
                self.collapse();return nil
            }
            if ev.modifierFlags.contains(.command) && ev.keyCode==43{self.edit();return nil}
            if ev.window===self.panel && ev.modifierFlags.contains(.command) && ev.keyCode==9 && NSPasteboard.general.availableType(from:[.tiff,.png]) != nil && NSPasteboard.general.string(forType:.string)==nil{self.model.pastePicture();return nil}
            return ev
        }
        if !installed{model.notice="快捷键被占用，请点菜单栏的桐木图标"}
        show(passive:true)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{expand();return true}
    func resize(){
        let observing=model.observing
        status.button?.image=observing ? NSImage(systemSymbolName:"eye.fill",accessibilityDescription:"观察中") : Brand.tray
        status.button?.title=observing ? " 观察中":""
        status.button?.toolTip=(installed ? "桐木  ⌥ 空格":"桐木")+" · 右键菜单"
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
        model.compact=false
        show()
        DispatchQueue.main.async { [weak self] in
            guard let self,!self.model.compact,self.panel.isVisible else{return}
            if !self.panel.isKeyWindow {self.panel.makeKeyAndOrderFront(nil)}
            guard !(self.panel.firstResponder is NSTextView) else{return}
            self.panel.selectNextKeyView(nil)
        }
    }
    func collapse(){
        model.stopVoice();model.compact=true
        if panel.isKeyWindow {panel.resignKey()}
        show(passive:true)
    }
    func hide(){model.stopVoice();model.compact=true;panel.orderOut(nil)}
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
        collapse()
        if editor==nil {
            let w=NSWindow(contentRect:NSRect(x:0,y:0,width:830,height:640),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
            w.title="桐木 · 技能库";w.isReleasedWhenClosed=false
            w.contentView=NSHostingView(rootView:LibraryView(model:model,draft:Binding(get:{self.draft},set:{self.draft=$0;self.model.objectWillChange.send()}),msg:Binding(get:{self.msg},set:{self.msg=$0;self.model.objectWillChange.send()}),dirty:Binding(get:{self.dirty},set:{self.dirty=$0})))
            w.center();editor=w
        }
        NSApp.activate(ignoringOtherApps:true);editor?.makeKeyAndOrderFront(nil)
    }
    @objc func watch(){model.toggleWatch()}
    @objc func menuClick(){
        guard NSApp.currentEvent?.type == .rightMouseUp else {toggle();return}
        let menu=NSMenu()
        menu.addItem(withTitle:panel.isVisible ? "隐藏助手":"显示助手",action:#selector(visibility),keyEquivalent:"").target=self
        menu.addItem(withTitle:"编辑技能…",action:#selector(edit),keyEquivalent:",").target=self
        menu.addItem(withTitle:model.observing ? "停止观察":"选择窗口…",action:#selector(watch),keyEquivalent:"").target=self
        menu.addItem(.separator())
        menu.addItem(withTitle:"退出桐木",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        if let button=status.button{menu.popUp(positioning:nil,at:NSPoint(x:0,y:button.bounds.minY),in:button)}
    }
    func applicationWillTerminate(_ note:Notification){key=nil;model.stopVoice()}
}
if CommandLine.arguments.contains("--test-bridge"){
    let model=Assistant()
    precondition(model.miniSize==NSSize(width:38,height:38))
    model.listening=true
    precondition(model.miniSize.height==70 && !model.recording)
    model.listening=false;model.compact=false
    let original=model.miniSize
    model.editText("这是一份较长的待检查会议纪要")
    precondition(original==NSSize(width:240,height:36) && model.miniSize==original)
    model.compact=true;model.compact=false
    precondition(!model.input.isEmpty)
    let skills=Skill.samples()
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
