import AppKit
import ScreenCaptureKit
import ApplicationServices

@MainActor final class Window: Surface {
    let pid: pid_t
    private(set) var id: CGWindowID
    private(set) var frame: CGRect
    let name: String
    private let bundleID: String?
    private let changed = Refresh(hint: "请保持目标窗口可见，回车重试")
    private let denied = Stop("缺少该 App 的控制权限，按 ⌥ 空格设置")
    private var generation = 0
    private var capturedGeneration = 0
    private var lastInput = 0.0
    private var completedAction = false
    private var anchor: CGWindowID
    var moveOverlay: ((CGPoint) -> Void)?
    var activity: ((String) -> Void)?
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    func interrupted() { generation += 1; lastInput = now }
    private var application: AXUIElement { AXUIElementCreateApplication(pid) }
    private let restricted = Stop("涉及敏感操作，请手动完成")
    private var lastImage: CGImage?

    private static func front() -> (pid_t, CGWindowID, CGRect, NSRunningApplication)? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != getpid(),
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                        kCGNullWindowID) as? [[String: Any]] else { return nil }
        for item in windows where (item[kCGWindowOwnerPID as String] as? Int32) == app.processIdentifier &&
                              (item[kCGWindowLayer as String] as? Int) == 0 {
            guard let number = item[kCGWindowNumber as String] as? UInt32,
                  let bounds = item[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width > 64, frame.height > 48 else { continue }
            return (app.processIdentifier, number, frame, app)
        }
        return nil
    }

    init(expected: pid_t? = nil) throws {
        guard let (pid, id, frame, app) = Self.front() else { throw Stop("请先点一下要操作的窗口") }
        guard expected == nil || expected == pid else { throw Stop("请回到原窗口按回车重试") }
        bundleID = app.bundleIdentifier
        anchor = id
        let bundle = (app.bundleIdentifier ?? "").lowercased()
        guard !["com.apple.terminal","com.googlecode.iterm2","com.apple.systempreferences",
                "com.apple.keychainaccess","com.apple.passwords","com.apple.securityagent",
                "com.apple.scripteditor2","com.mitchellh.ghostty"].contains(bundle) else { throw restricted }
        self.pid = pid
        self.id = id
        self.frame = frame
        name = app.localizedName ?? "当前窗口"
    }

    // Snapshot geometry belongs to a single prediction. Follow app-created
    // sheets and windows on the next observation, never click stale pixels.
    static func matches(_ id: CGWindowID, _ frame: CGRect, _ newID: CGWindowID, _ next: CGRect) -> Bool {
        id == newID && abs(frame.minX - next.minX) <= 1 && abs(frame.minY - next.minY) <= 1 &&
            abs(frame.width - next.width) <= 1 && abs(frame.height - next.height) <= 1
    }

    private func settle() async throws {
        let deadline = now + 25
        var warned = false
        while now < deadline {
            try Task.checkCancellation()
            if let (p, i, f, _) = Self.front(), p == pid, now - lastInput > 0.6,
               (i == anchor || completedAction) {
                if !Setup.controlAllowed(bundleID) { throw denied }
                id = i
                frame = f
                anchor = i
                capturedGeneration = generation
                if warned { activity?("已回到" + name) }
                return
            }
            if !warned && now > deadline - 24 {
                warned = true
                activity?("切回" + name + "后继续")
            }
            try await Task.sleep(nanoseconds: 180_000_000)
        }
        throw Stop("请回到" + name + "，回车重试")
    }

    private func check() throws {
        try Task.checkCancellation()
        guard generation == capturedGeneration,
              let (p, i, f, _) = Self.front(), p == pid, Self.matches(id, frame, i, f)
        else { throw changed }
    }

    private func image() async throws -> CGImage {
        try check()
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: {
            $0.windowID == id && $0.owningApplication?.processID == pid
        }) else { throw changed }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        let scale = min(1.5, 1088 / frame.width, 768 / frame.height)
        config.width = Int((frame.width * scale).rounded())
        config.height = Int((frame.height * scale).rounded())
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        config.capturesAudio = false
        let shot = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        try check()
        return shot
    }

    func capture() async throws -> Data {
        try await settle()
        let shot = try await image()
        lastImage = shot
        guard let data = NSBitmapImageRep(cgImage: shot).representation(using: .png, properties: [:])
        else { throw Stop("无法读取目标窗口") }
        return data
    }

    // Compare a small patch under the intended pointer again after local inference.
    static func similar(_ before: CGImage, _ after: CGImage, _ p: CGPoint, _ frame: CGRect) -> Bool {
        guard before.width == after.width && before.height == after.height else { return false }
        let x = (p.x - frame.minX) * CGFloat(before.width) / frame.width
        let y = (p.y - frame.minY) * CGFloat(before.height) / frame.height
        let region = CGRect(x: x - 30, y: y - 18, width: 60, height: 36).integral
        func sample(_ image: CGImage) -> [UInt8]? {
            guard let crop = image.cropping(to: region) else { return nil }
            var data = [UInt8](repeating: 0, count: 24 * 16)
            let ok = data.withUnsafeMutableBytes { bytes -> Bool in
                guard let context = CGContext(data: bytes.baseAddress, width: 24, height: 16,
                    bitsPerComponent: 8, bytesPerRow: 24, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                context.draw(crop, in: CGRect(x: 0, y: 0, width: 24, height: 16))
                return true
            }
            return ok ? data : nil
        }
        guard let a = sample(before), let b = sample(after) else { return false }
        return zip(a, b).filter { abs(Int($0) - Int($1)) > 26 }.count < a.count / 8
    }

    private func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, key as CFString, &value)
        return value
    }

    private func inspect(_ element: AXUIElement, typing: Bool = false) throws {
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success else { throw changed }
        // A web view can expose AX elements from a WebKit content process.
        if owner != pid {
            let id = NSRunningApplication(processIdentifier: owner)?.bundleIdentifier ?? ""
            guard id.hasPrefix("com.apple.WebKit.WebContent") else { throw changed }
        }
        let role = attribute(element, kAXRoleAttribute) as? String ?? ""
        let info = [kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
                    kAXPlaceholderValueAttribute].compactMap { attribute(element, $0) as? String }
                         .joined(separator: " ").lowercased()
        if ["securetextfield","password","密码","验证码","verification code","付款","支付",
            "确认转账","pay now","永久删除","erase all","允许访问"].contains(where: info.contains) {
            throw restricted
        }
        if typing && !["AXTextField","AXTextArea","AXComboBox","AXSearchField","AXWebArea",
                       "AXDocument"].contains(role) { throw Stop("请先点入可编辑的文本框") }
    }

    private func pointer(_ p: CGPoint) throws {
        try check()
        guard frame.contains(p), Setup.controlAllowed(bundleID) else { throw denied }
        moveOverlay?(p)
        // Check ownership independently of AX. Some canvases do not expose
        // children. A missing AX node alone does not imply a changed window.
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID) as? [[String: Any]] else { throw changed }
        var visible = false
        for item in list {
            guard let bounds = item[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.contains(p),
                  let window = item[kCGWindowNumber as String] as? UInt32,
                  let owner = item[kCGWindowOwnerPID as String] as? Int32,
                  (item[kCGWindowAlpha as String] as? Double ?? 1) > 0.05 else { continue }
            if owner == getpid() { continue }
            if window == id && owner == pid { visible = true; break }
            if (item[kCGWindowLayer as String] as? Int ?? 0) == 0 || owner != pid {
                throw Refresh(hint: "目标被遮挡，请移开上面的窗口")
            }
        }
        guard visible else { throw changed }
        var element: AXUIElement?
        let code = AXUIElementCopyElementAtPosition(application, Float(p.x), Float(p.y), &element)
        if code == .apiDisabled { throw denied }
        if code == .success, let element { try inspect(element) }
        else if code != .noValue && code != .notImplemented { throw changed }
    }

    private func focus(typing: Bool = false) throws {
        try check()
        guard Setup.controlAllowed(bundleID) else { throw denied }
        guard let element = attribute(application, kAXFocusedUIElementAttribute),
              CFGetTypeID(element) == AXUIElementGetTypeID() else {
            throw Refresh(hint: "请点入目标输入框后重试")
        }
        try inspect(element as! AXUIElement, typing: typing)
    }

    func perform(_ action: Action, for instruction: String) async throws {
        let inputs = try Input.plan(action, in: frame, instruction: instruction)
        if action.x != nil, let before = lastImage {
            let after = try await image()
            let p = try action.point(frame)
            guard Self.similar(before, after, p, frame) else { throw changed }
        }
        // Never replay a partially executed compound action (click + type,
        // clear + type, drag). Only pre-dispatch changes are retryable.
        var sent = false
        do {
            for input in inputs {
                try check()
                switch input {
                case let .click(p, count, right):
                    try pointer(p)
                    sent = true
                    try Input.mouse(.mouseMoved, p)
                    for n in 1...count {
                        try Input.mouse(right ? .rightMouseDown : .leftMouseDown, p, right: right, count: n)
                        try Input.mouse(right ? .rightMouseUp : .leftMouseUp, p, right: right, count: n)
                    }
                    try await Task.sleep(nanoseconds: 140_000_000)
                case let .move(p):
                    try pointer(p)
                    sent = true
                    try Input.mouse(.mouseMoved, p)
                case let .drag(start, end):
                    try pointer(start)
                    try pointer(end)
                    sent = true
                    try Input.mouse(.mouseMoved, start)
                    try Input.mouse(.leftMouseDown, start)
                    var current = start
                    defer { try? Input.mouse(.leftMouseUp, current) }
                    for index in 1...18 {
                        try await Task.sleep(nanoseconds: 18_000_000)
                        try check()
                        let t = CGFloat(index) / 18
                        current = CGPoint(x: start.x + t * (end.x - start.x), y: start.y + t * (end.y - start.y))
                        try Input.mouse(.leftMouseDragged, current)
                    }
                case let .scroll(p, dy, dx):
                    try pointer(p)
                    sent = true
                    try Input.mouse(.mouseMoved, p)
                    let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                        wheel1: dy, wheel2: dx, wheel3: 0)
                    event?.location = p
                    try Input.send(event)
                case .focus: try focus(typing: true)
                case let .key(code, flags):
                    try focus()
                    sent = true
                    try Input.press(code, flags)
                case let .text(value):
                    for chunk in Input.chunks(value) {
                        try focus(typing: true)
                        sent = true
                        try Input.press(0, utf16: chunk)
                        try await Task.sleep(nanoseconds: 15_000_000)
                    }
                }
            }
            completedAction = true
        } catch let error as Refresh {
            if sent { throw Stop("已执行部分操作，请核对后继续") }
            throw error
        }
    }
}
