import AppKit
import Combine
import OSLog
import ApplicationServices

@MainActor final class DirectDesk: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = Assistant()
    private let cache = ModelCache()
    private var activity: NSObjectProtocol?
    private let log = Logger(subsystem: "local.tongmu.skycua.direct", category: "run")
    private lazy var setup = Setup(model)
    private var panel: FloatPanel!
    private var status: NSStatusItem!
    private var shortcut: HotKey?
    private var sizing: AnyCancellable?
    private var globalMonitor: Any?
    private var appMonitor: Any?
    private var outsideMonitor: Any?
    private var showingMenu = false
    private var tick: Timer?
    private var phase = ""
    private var began = Date()
    private var originalOrigin: NSPoint?
    private var noticeTimer: DispatchWorkItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let item = NSMenuItem()
        menu.addItem(item)
        let appmenu = NSMenu()
        item.submenu = appmenu
        appmenu.addItem(withTitle: "退出桐木", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenuItem()
        menu.addItem(edit)
        let em = NSMenu(title: "编辑")
        edit.submenu = em
        for (n, a, k) in [("撤销","undo:","z"),("剪切","cut:","x"),("复制","copy:","c"),
                          ("粘贴","paste:","v"),("全选","selectAll:","a")] {
            em.addItem(withTitle: n, action: NSSelectorFromString(a), keyEquivalent: k)
        }
        NSApp.mainMenu = menu
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = Brand.tray
        status.button?.target = self
        status.button?.action = #selector(menuClick)
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        panel = FloatPanel.make(model: model, showMenu: { [weak self] in self?.controls() })
        panel.title = "桐木 SkyCUA"
        panel.delegate = self
        panel.contextMenuAction = { [weak self] in self?.controls() }
        model.expand = { [weak self] in self?.expand() }
        model.prepare = { [weak self] in self?.cache.warm() }
        model.submit = { [weak self] instruction in self?.submit(instruction) }
        sizing = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self, self.panel.frame.size != self.model.miniSize else { return }
            self.resize()
        }
        let key = HotKey(key: .space, modifiers: [.option])
        key.keyDownHandler = { [weak self] in self?.toggle() }
        shortcut = key
        let installed = HotKeysController.hotKeys.values.contains { $0.hotKey === key && $0.carbonEventHotKey != nil }
        model.shortcutAvailable = installed
        model.setupAction = { [weak self] in self?.setup.begin() }
        setup.changed = { [weak self] in
            guard let self else { return }
            self.model.compact = false
            self.resize()
            self.panel.orderFrontRegardless()
        }
        status.button?.toolTip = installed ? "桐木  ⌥ 空格" : "打开桐木"
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, event.keyCode == 53,
                  (event.window?.firstResponder as? NSTextView)?.hasMarkedText() != true else { return event }
            self.stop()
            return nil
        }
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching:
            [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
                guard let self, !self.showingMenu, !self.model.compact,
                      !self.model.listening, !self.setup.active, !self.model.working else { return }
                self.shrink()
        }
        expand()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !model.working { expand() }
        return false
    }

    private func resize() {
        let size = model.miniSize
        let area = (panel.screen ?? NSScreen.main)?.visibleFrame ?? panel.frame
        let x = max(area.minX, min(panel.frame.midX - size.width / 2, area.maxX - size.width))
        let y = max(area.minY, min(panel.frame.maxY - size.height, area.maxY - size.height))
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
        panel.invalidateShadow()
    }

    private func expand() {
        guard !model.working else { return }
        if !setup.active { setup.check(NSWorkspace.shared.frontmostApplication) }
        model.compact = false
        resize()
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isKeyWindow, !self.model.compact,
                  !(self.panel.firstResponder is NSTextView) else { return }
            self.panel.selectNextKeyView(nil)
        }
    }

    private func shrink() {
        model.compact = true
        resize()
        panel.showPassively()
    }

    func windowDidResignKey(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.showingMenu, !self.model.compact, !self.panel.isKeyWindow,
                  !self.model.listening, !self.model.working, !self.setup.active, self.panel.isVisible else { return }
            self.shrink()
        }
    }

    private func toggle() {
        if model.working { stop() }
        else if model.setup != nil && panel.isVisible && !model.compact { setup.begin() }
        else if !panel.isVisible || model.compact || !panel.isKeyWindow { expand() }
        else { stop() }
    }

    @objc private func menuClick() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            controls()
        } else { toggle() }
    }

    private func controls() {
        showingMenu = true
        defer { showingMenu = false }
        let menu = NSMenu()
        if model.working {
            menu.addItem(withTitle: "停止执行", action: #selector(stop), keyEquivalent: "").target = self
        } else {
            menu.addItem(withTitle: panel.isVisible ? "隐藏悬浮窗" : "显示悬浮窗",
                         action: #selector(visibility), keyEquivalent: "").target = self
        }
        menu.addItem(withTitle: "退出桐木", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func visibility() {
        if panel.isVisible { setup.cancel(); model.stopVoice(); panel.orderOut(nil) }
        else { expand() }
    }

    private func display(_ message: String) {
        phase = message
        updateProgress()
    }

    private func updateProgress() {
        let seconds = max(0, Int(Date().timeIntervalSince(began)))
        model.progress = phase + " · " + String(seconds) + " 秒"
    }

    private func submit(_ instruction: String) {
        noticeTimer?.cancel()
        let front = NSWorkspace.shared.frontmostApplication
        let query = WebSearch.keywords(instruction)
        let search = query != nil
        if !search, WebSearch.needsClarification(instruction) {
            model.notify("请确认搜索词，修改后回车")
            return
        }
        guard search || setup.check(front) else {
            setup.begin()
            return
        }
        let expected = front?.processIdentifier
        let image: Data?
        do { image = search ? try WebSearch.inputImage(panel.contentView!) : nil }
        catch { model.notify(error.localizedDescription); return }
        setup.cancel()
        model.notify("")
        began = Date()
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep],
                                                          reason: "桐木正在执行本次指令")
        if let query {
            log.notice("route=web-search")
            display("正在搜「" + String(query.prefix(8)) + "」")
        } else {
            log.notice("route=desktop")
            display("正在读取窗口")
        }
        model.compact = false
        resize()
        originalOrigin = panel.frame.origin
        panel.showPassively()
        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateProgress() }
        }
        model.panelRun = Task { [weak self] in
            guard let self else { return }
            var outcome = "已停止"
            do {
                try Task.checkCancellation()
                if let image {
                    self.monitor(nil)
                    let session = try self.cache.take(search: true)
                    let action = try await session.predict(image, instruction, accepted: false)
                    let url = try WebSearch.url(for: instruction, action: action)
                    try Task.checkCancellation()
                    self.display("正在打开浏览器")
                    guard NSWorkspace.shared.open(url) else { throw Stop("请检查默认浏览器") }
                    self.log.notice("search handed to browser")
                    outcome = "已打开搜索结果"
                } else {
                    try await Task.sleep(nanoseconds: 120_000_000)
                    let target = try Window(expected: expected == getpid() ? nil : expected)
                    self.monitor(target)
                    target.moveOverlay = { [weak self] point in self?.avoid(point) }
                    target.activity = { [weak self] hint in self?.display(hint) }
                    let session = try self.cache.take(search: false)
                    outcome = try await execute(instruction, on: target, using: session, phase: { phase in
                        self.display(phase)
                        self.log.info("stage=\(phase, privacy: .public)")
                    }) { step in
                        self.display("读取" + target.name + "窗口")
                        self.status.button?.toolTip = "\(target.name) · 第 \(step) 步 · Esc 停止"
                    }
                }
            } catch {
                if !Task.isCancelled {
                    outcome = error.localizedDescription
                    self.log.error("action failed, type=\(String(describing: type(of: error)), privacy: .public)")
                }
            }
            self.finish(outcome)
        }
    }

    private func avoid(_ point: CGPoint) {
        guard let top = NSScreen.screens.first?.frame.maxY, let area = panel.screen?.visibleFrame else { return }
        let screenPoint = CGPoint(x: point.x, y: top - point.y)
        guard panel.frame.insetBy(dx: -6, dy: -6).contains(screenPoint) else { return }
        let x = screenPoint.x > area.midX ? area.minX + 10 : area.maxX - panel.frame.width - 10
        panel.setFrameOrigin(NSPoint(x: x, y: panel.frame.minY))
    }

    private func monitor(_ target: Window?) {
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching:
            [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]) {
                [weak self, weak target] event in
                guard event.cgEvent?.getIntegerValueField(.eventSourceUserData) != Input.stamp else { return }
                if event.type == .keyDown && event.keyCode == 53 { self?.model.cancelReply() }
                else { target?.interrupted() }
        }
        appMonitor = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak target] _ in
            Task { @MainActor in target?.interrupted() }
        }
    }

    private func finish(_ result: String) {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let appMonitor { NSWorkspace.shared.notificationCenter.removeObserver(appMonitor) }
        globalMonitor = nil
        appMonitor = nil
        cache.release()
        if let activity { ProcessInfo.processInfo.endActivity(activity); self.activity = nil }
        status.button?.title = ""
        status.button?.toolTip = result
        tick?.invalidate()
        tick = nil
        if let origin = originalOrigin { panel.setFrameOrigin(origin) }
        originalOrigin = nil
        if ["已完成", "已打开搜索结果", "模型判断无需操作"].contains(result) { model.input = "" }
        model.panelRun = nil
        if result != "已停止" {
            model.notify(result)
            model.compact = false
            resize()
            panel.showPassively()
            let timer = DispatchWorkItem { [weak self] in
                guard let self, self.model.notice == result, !self.model.working else { return }
                self.model.notify("")
                if !self.panel.isKeyWindow && self.panel.isVisible { self.shrink() }
            }
            noticeTimer = timer
            DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: timer)
        } else {
            expand()
        }
    }

    @objc private func stop() {
        if model.working { model.cancelReply() }
        else { setup.cancel(); model.stopVoice(); shrink() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.cancelReply()
        cache.stop()
        model.stopVoice()
        shortcut = nil
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = DirectDesk()
    app.setActivationPolicy(.accessory)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
