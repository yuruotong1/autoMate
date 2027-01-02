import SwiftUI
import AppKit

// A native control receives the first click even when another app owns the
// keyboard. The 36 pt hit area includes the margin around the 24 pt glyph.
final class CaptureButton: NSButton {
    var invoke: (() -> Void)?
    var mode: Mode = .mic { didSet { needsDisplay = true } }
    enum Mode { case mic, submit, stop }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { false }
    @objc func pressed() { invoke?() }
    override func draw(_ dirtyRect: NSRect) {
        let circle = NSRect(x: bounds.midX - 12, y: bounds.midY - 12, width: 24, height: 24)
        (mode == .stop ? NSColor(red: 0.05, green: 0.46, blue: 0.35, alpha: 1) : .black)
            .withAlphaComponent(isHighlighted ? 0.65 : 1).setFill()
        NSBezierPath(ovalIn: circle).fill()
        let symbol = mode == .mic ? "mic.fill" : mode == .submit ? "arrow.up" : "stop.fill"
        let style = NSImage.SymbolConfiguration(pointSize: mode == .stop ? 10 : 13, weight: .semibold)
            .applying(.init(paletteColors: [.white]))
        guard let mark = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(style) else { return }
        mark.draw(in: NSRect(x: bounds.midX - mark.size.width / 2, y: bounds.midY - mark.size.height / 2,
                             width: mark.size.width, height: mark.size.height), from: .zero, operation: .sourceOver,
                  fraction: 1, respectFlipped: true, hints: nil)
    }
}

struct VoiceButton: NSViewRepresentable {
    @ObservedObject var model: Assistant
    func makeNSView(context: Context) -> CaptureButton {
        let b = CaptureButton(frame: .zero)
        b.isBordered = false
        b.title = ""
        b.focusRingType = .none
        b.target = b
        b.action = #selector(CaptureButton.pressed)
        b.setButtonType(.momentaryChange)
        b.invoke = { [weak model] in model?.primaryAction() }
        return b
    }
    func updateNSView(_ button: CaptureButton, context: Context) {
        let hasText = !model.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        button.mode = model.working || model.listening ? .stop : hasText ? .submit : .mic
        let name = model.working ? "停止执行" : model.listening ? "结束听写并执行" : hasText ? "执行" : "语音输入"
        button.setAccessibilityLabel(name)
        button.toolTip = name
    }
}
