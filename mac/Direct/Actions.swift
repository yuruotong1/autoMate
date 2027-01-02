import AppKit

enum Input {
    case click(CGPoint, Int, Bool), move(CGPoint), drag(CGPoint, CGPoint)
    case scroll(CGPoint, Int32, Int32)
    case key(CGKeyCode, CGEventFlags), text(String), focus

    static let stamp: Int64 = 0x544f4e474d55
    static let keys: [String: CGKeyCode] = [
        "enter":36, "return":36, "tab":48, "space":49, "backspace":51, "escape":53,
        "home":115, "pageup":116, "delete":117, "end":119, "pagedown":121,
        "arrowleft":123, "arrowright":124, "arrowdown":125, "arrowup":126,
        "a":0, "s":1, "d":2, "f":3, "h":4, "g":5, "z":6, "x":7, "c":8, "v":9,
        "b":11, "q":12, "w":13, "e":14, "r":15, "y":16, "t":17, "1":18, "2":19,
        "3":20, "4":21, "6":22, "5":23, "9":25, "7":26, "8":28, "0":29,
        "o":31, "u":32, "i":34, "p":35, "l":37, "j":38, "k":40, "n":45, "m":46
    ]

    static func plan(_ action: Action, in frame: CGRect, instruction: String) throws -> [Input] {
        let unsupported = Stop("此操作需要你手动完成")
        func point() throws -> CGPoint { try action.point(frame) }
        switch action.kind {
        case "click", "double_click", "triple_click", "right_click":
            let n = action.kind == "double_click" ? 2 : action.kind == "triple_click" ? 3 : 1
            return [.click(try point(), n, action.kind == "right_click")]
        case "hover": return [.move(try point())]
        case "drag": return [.drag(try point(), try action.point(frame, end: true))]
        case "scroll":
            let p = action.x == nil ? CGPoint(x: frame.midX, y: frame.midY) : try point()
            let n = Int32(min(8, max(1, action.amount ?? 3)) * 65)
            switch action.direction {
            case "up": return [.scroll(p, n, 0)]
            case "down": return [.scroll(p, -n, 0)]
            case "left": return [.scroll(p, 0, n)]
            case "right": return [.scroll(p, 0, -n)]
            default: throw unsupported
            }
        case "key":
            guard let name = action.key?.lowercased(), let code = keys[name] else { throw unsupported }
            return [.key(code, [])]
        case "hotkey":
            let combo = (action.combo ?? "").lowercased()
            if combo == "shift+tab" { return [.key(48, .maskShift)] }
            let parts = combo.components(separatedBy: "+")
            guard parts.count == 2, ["control","meta","command","cmd"].contains(parts[0]),
                  ["a","c","v","x","z","s","f","l","r","b","i","u","k"].contains(parts[1]),
                  let code = keys[parts[1]] else { throw unsupported }
            if parts[1] == "v" && !instruction.lowercased().contains("paste") &&
                !instruction.contains("粘贴") && !instruction.contains("黏贴") { throw unsupported }
            return [.key(code, .maskCommand)]
        case "type":
            guard var text = action.text, action.select != true, text.utf16.count <= 2048 else {
                throw unsupported
            }
            let submit = action.enter == true || text.hasSuffix("\n")
            if text.hasSuffix("\n") { text.removeLast() }
            guard !text.isEmpty, text.rangeOfCharacter(from: .controlCharacters) == nil else {
                throw unsupported
            }
            var result: [Input] = []
            if action.x != nil { result.append(.click(try point(), 1, false)) }
            result.append(.focus)
            if action.clear == true { result.append(.key(0, .maskCommand)) }
            result.append(.text(text))
            if submit { result.append(.key(36, [])) }
            return result
        default: throw unsupported
        }
    }

    static func send(_ event: CGEvent?) throws {
        guard let event else { throw Stop("无法生成操作，已停止") }
        event.setIntegerValueField(.eventSourceUserData, value: stamp)
        event.post(tap: .cghidEventTap)
    }

    static func mouse(_ type: CGEventType, _ p: CGPoint, right: Bool = false, count: Int = 1) throws {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p,
                            mouseButton: right ? .right : .left)
        event?.setIntegerValueField(.mouseEventClickState, value: Int64(count))
        try send(event)
    }

    static func press(_ code: CGKeyCode, _ flags: CGEventFlags = [], utf16: [UInt16] = []) throws {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            event?.flags = flags
            if !utf16.isEmpty {
                event?.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: utf16)
            }
            try send(event)
        }
    }

    static func chunks(_ text: String) -> [[UInt16]] {
        var result = [[UInt16]]()
        var buffer = [UInt16]()
        for scalar in text.unicodeScalars {
            if buffer.count + scalar.utf16.count > 16 {
                result.append(buffer)
                buffer = []
            }
            buffer.append(contentsOf: scalar.utf16)
        }
        if !buffer.isEmpty { result.append(buffer) }
        return result
    }
}
