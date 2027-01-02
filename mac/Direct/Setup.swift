import AppKit
import ApplicationServices
import SwiftUI

enum SetupStep: Equatable {
    case start, control, screen
    static func next(control: Bool, screen: Bool) -> Self? {
        if !control { return .control }
        return screen ? nil : .screen
    }
    var title: String {
        switch self {
        case .start: return "首次使用"
        case .control: return "允许桐木操作窗口"
        case .screen: return "允许桐木查看窗口"
        }
    }
    var text: String {
        switch self {
        case .start: return "按提示允许窗口控制和录屏。仅在使用语音时请求麦克风。"
        case .control:
            if #available(macOS 27.3, *) {
                return "点 ＋ 添加「桐木 SkyCUA」，选取要控制的 App。需要全局权限可选「覆盖系统保护」。"
            }
            return "在系统设置中打开「桐木 SkyCUA」的控制权限。"
        case .screen: return "在「录屏与系统录音」中打开「桐木 SkyCUA」。若系统提示，请退出并重新打开。"
        }
    }
}

struct SetupCard: View {
    let step: SetupStep
    let shortcut: Bool
    let action: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack {
                Text(step.title).font(.system(size: 13, weight: .semibold))
                Spacer()
                if shortcut { Text("⌥ 空格").font(.system(size: 11)).foregroundStyle(.secondary) }
            }
            Text(step.text).font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).lineLimit(3).minimumScaleFactor(0.9)
            Spacer(minLength: 0)
            Button(action: action) {
                Text(step == .start ? "开始授权" : "打开系统设置")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 29)
                    .background(Color(red: 0.05, green: 0.43, blue: 0.33), in: Capsule())
            }
        }.padding(.horizontal, 13).padding(.bottom, 11).frame(height: 131)
    }
}

@MainActor final class Setup {
    private let model: Assistant
    private var target: String?
    private var watch: Task<Void, Never>?
    private var asked = Set<String>()
    var active: Bool { watch != nil }
    var changed: (() -> Void)?

    init(_ model: Assistant) { self.model = model }

    static func controlAllowed(_ bundle: String?, prompt: Bool = false) -> Bool {
        var options: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt]
        if #available(macOS 27.3, *), let bundle {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = bundle
        }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    private func missing() -> SetupStep? {
        guard Self.controlAllowed(target) else { return .control }
        return CGPreflightScreenCaptureAccess() ? nil : .screen
    }

    @discardableResult func check(_ app: NSRunningApplication?) -> Bool {
        if active { return false }
        if let app, app.processIdentifier != getpid(), app.bundleIdentifier != "com.apple.systempreferences" {
            target = app.bundleIdentifier
        } else { target = nil }
        let ready = missing() == nil
        model.setup = ready ? nil : .start
        return ready
    }

    func cancel() {
        watch?.cancel()
        watch = nil
        model.setup = nil
    }

    func begin() {
        if active {
            if let step = missing() { open(step) } else { done() }
            return
        }
        model.notify("")
        guard let step = missing() else { done(); return }
        watch = Task { [weak self] in
            for _ in 0..<300 {
                try? await Task.sleep(nanoseconds: 800_000_000)
                guard let self, !Task.isCancelled else { return }
                guard let next = self.missing() else { self.done(); return }
                if next != self.model.setup { self.request(next) }
            }
            self?.watch = nil
        }
        request(step)
    }

    private func request(_ step: SetupStep) {
        model.setup = step
        changed?()
        let key = step == .control ? "control." + (target ?? "") : "screen"
        guard asked.insert(key).inserted else { open(step); return }
        if step == .control {
            _ = Self.controlAllowed(target, prompt: true)
            if #available(macOS 27.3, *) {
                // New macOS versions may register a request without showing an alert.
                open(step)
            }
        } else {
            _ = CGRequestScreenCaptureAccess()
        }
    }

    private func open(_ step: SetupStep) {
        let pane = step == .control ? "Accessibility" : "ScreenCapture"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane) {
            NSWorkspace.shared.open(url)
        }
    }

    private func done() {
        cancel()
        model.notify(model.input.isEmpty ? "授权完成，回到目标窗口即可使用" : "已授权，回到目标窗口按回车执行")
        changed?()
    }
}
