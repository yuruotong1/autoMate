import AppKit
import AVFoundation

// No screen recording, real microphone or system input events in this fixture.
@MainActor final class Fixture: NSObject, Surface {
    var result = ""
    var invalidateOnce = false
    var observed = 0
    var executed = 0
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 896, height: 544))
    let buttons = [NSButton(), NSButton()]

    override init() {
        super.init()
        for (i, button) in buttons.enumerated() {
            button.frame = NSRect(x: i == 0 ? 456 : 606, y: 115, width: 132, height: 55)
            button.title = i == 0 ? "取消" : "导出"
            button.target = self
            button.action = #selector(pressed(_:))
            view.addSubview(button)
        }
    }

    @objc func pressed(_ button: NSButton) {
        precondition(result.isEmpty, "Unexpected repeated action")
        result = button.title
    }

    func capture() async throws -> Data {
        observed += 1
        let image = NSImage(size: view.bounds.size, flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            func label(_ str: String, _ x: Int, _ y: Int, _ size: CGFloat, _ ink: NSColor = .black) {
                (str as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
                    .font: NSFont.systemFont(ofSize: size), .foregroundColor: ink
                ])
            }
            if self.result.isEmpty {
                label("导出文档", 158, 378, 32)
                label("文件名称", 158, 310, 18)
                label("旅行计划.pdf", 174, 255, 21)
                for (i, button) in self.buttons.enumerated() {
                    (i == 0 ? NSColor(white: 0.94, alpha: 1) : NSColor.systemBlue).setFill()
                    NSBezierPath(roundedRect: button.frame, xRadius: 12, yRadius: 12).fill()
                    label(button.title, Int(button.frame.minX) + 42, 129, 22, i == 0 ? .black : .white)
                }
            } else {
                label(self.result == "取消" ? "已取消导出" : "文档已成功导出", 260, 250, 34)
            }
            return true
        }
        return NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
    }

    func perform(_ action: Action, for instruction: String) async throws {
        if invalidateOnce {
            invalidateOnce = false
            throw Refresh(hint: "simulate window movement during inference")
        }
        executed += 1
        let inputs = try Input.plan(action, in: view.bounds, instruction: instruction)
        guard case let .click(point, 1, false) = inputs.first,
              let button = view.hitTest(CGPoint(x: point.x, y: view.bounds.height - point.y)) as? NSButton
        else { throw Stop("Model missed the fixture button " + action.kind) }
        print("model →", action.kind, Int(point.x), Int(point.y), "→", button.title)
        button.performClick(nil)
    }
}

@main struct Test {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let worker = URL(fileURLWithPath: CommandLine.arguments[1])
        let assistant = Assistant()
        let panel = FloatPanel.make(model: assistant, showMenu: {})
        precondition(panel.frame.size == NSSize(width: 26, height: 26))
        precondition(!panel.canBecomeKey && !panel.isVisible)
        if let screen = panel.screen {
            precondition(abs(panel.frame.maxY - screen.visibleFrame.maxY + 12) < 1)
        }
        assistant.compact = false
        precondition(panel.canBecomeKey && assistant.miniSize == NSSize(width: 240, height: 36))
        precondition(SetupStep.next(control: false, screen: false) == .control)
        precondition(SetupStep.next(control: true, screen: false) == .screen)
        precondition(SetupStep.next(control: true, screen: true) == nil)
        assistant.setup = .start
        precondition(assistant.miniSize == NSSize(width: 240, height: 167))
        assistant.setup = nil
        assistant.listening = true
        assistant.recording = true
        precondition(assistant.miniSize == NSSize(width: 240, height: 36))
        assistant.stopVoice()
        print("top positioning / focus / original icon, text and voice sizes passed")
        var submitted: [String] = []
        assistant.submit = { submitted.append($0) }
        assistant.editText("点击蓝色的导出按钮")
        assistant.send()
        assistant.editText("  ")
        assistant.send()
        precondition(submitted == ["点击蓝色的导出按钮"])
        var spoken = "请点击取消按钮"
        if #available(macOS 26, *), CommandLine.arguments.count > 2 {
            let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[2]))
            let voice = Utterance()
            assistant.bind(voice)
            try await voice.start()
            while file.framePosition < file.length {
                let data = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024)!
                try file.read(into: data)
                voice.receive(data)
            }
            assistant.dictate() // second tap finalizes instead of discarding the last words
            for _ in 0..<150 where assistant.listening { try await Task.sleep(nanoseconds: 100_000_000) }
            guard submitted.count == 2, submitted[1].contains("取消") else { throw Stop("offline speech failed") }
            spoken = submitted[1]
            print("PCM → local Chinese → submit:", spoken)
        }
        let s = "你好🌍🫶🏽, hello world! 复制粘贴 ✓"
        let chunks = Input.chunks(s)
        precondition(chunks.allSatisfy { $0.count <= 16 })
        precondition(chunks.map { String(decoding: $0, as: UTF16.self) }.joined() == s)
        func decode(_ json: String) throws -> Action {
            try JSONDecoder().decode(Action.self, from: Data(json.utf8))
        }
        let frame = CGRect(x: -1100, y: 20, width: 1001, height: 501)
        precondition(Window.matches(3, frame, 3, frame.offsetBy(dx: 0.5, dy: 1)))
        precondition(!Window.matches(3, frame, 4, frame))
        precondition(!Window.matches(3, frame, 3, frame.offsetBy(dx: 45, dy: 0)))
        let a = try decode(#"{"kind":"drag","x":0,"y":999,"x2":999,"y2":0,"uncertainty":0.2}"#)
        guard case let .drag(p, q) = try Input.plan(a, in: frame, instruction: "拖动").first,
              p == CGPoint(x: -1100, y: 520), q == CGPoint(x: -100, y: 20) else { fatalError() }
        let typ = try decode(#"{"kind":"type","text":"你好\n","clear":true,"uncertainty":0.1}"#)
        let parts = try Input.plan(typ, in: frame, instruction: "输入你好并回车")
        guard parts.count == 4, case .focus = parts[0], case .key(0, .maskCommand) = parts[1],
              case .text("你好") = parts[2], case .key(36, []) = parts[3] else { fatalError() }
        let bad = try decode(#"{"kind":"click","x":1000,"y":33,"uncertainty":0.1}"#)
        precondition((try? Input.plan(bad, in: frame, instruction: "点击")) == nil)
        precondition(a.repeats(a))
        print("voice / unicode / coordinates / keyboard / rejection checks passed")
        let query = "帮我搜一下新闻"
        for phrase in [query, "帮我搜一下新闻。","帮我搜一下，新闻！", "帮我，搜一下 新闻",
                       "嗯，帮我搜一下新闻。","请帮我搜索一下「新闻」", "帮我搜一下新闻，"] {
            precondition(WebSearch.keywords(phrase) == "新闻", phrase)
        }
        precondition(WebSearch.keywords("搜一下 C++ 教程") == "C++ 教程")
        precondition(WebSearch.keywords("帮我搜一下新闻，然后删除") == nil)
        precondition(WebSearch.needsClarification("帮我搜一下"))
        precondition(WebSearch.keywords("帮我搜一下我的密码") == nil)
        precondition(WebSearch.keywords("在当前页面搜一下新闻") == nil)
        precondition(WebSearch.keywords("帮我搜一下我的密码") == nil)
        precondition(WebSearch.keywords("点击搜索框") == nil)
        let pool = ModelCache(worker: worker)
        defer { pool.stop() }
        var voiceQuery = query
        if #available(macOS 26, *), CommandLine.arguments.count > 3 {
            pool.warm()
            let source = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[3]))
            let listening = Assistant()
            listening.submit = { voiceQuery = $0 }
            voiceQuery = ""
            let utterance = Utterance()
            listening.bind(utterance)
            try await utterance.start()
            while source.framePosition < source.length {
                let data = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: 1024)!
                try source.read(into: data)
                utterance.receive(data)
            }
            listening.primaryAction()
            for _ in 0..<120 where listening.listening { try await Task.sleep(nanoseconds: 100_000_000) }
            guard WebSearch.keywords(voiceQuery) == "新闻" else { throw Stop("voice search did not route") }
            print("voice → search:", voiceQuery)
        }
        let queryModel = Assistant()
        queryModel.compact = false
        queryModel.editText(query)
        let queryPanel = FloatPanel.make(model: queryModel, showMenu: {})
        let queryFrame = try WebSearch.inputImage(queryPanel.contentView!)
        for instruction in [query,voiceQuery] {
            let policy = try pool.take(search: true)
            defer { pool.release() }
            let start = Date()
            let answer = try await policy.predict(queryFrame, instruction, accepted: false)
            let url = try WebSearch.url(for: instruction, action: answer)
            print("search latency:", Date().timeIntervalSince(start))
            precondition(url.host == "www.bing.com")
            precondition(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "新闻")
            print("local model → browser URL (no network):", url.absoluteString)
        }
        for (task, expected) in [(submitted[0],"导出"), (spoken,"取消")] {
            let fixture = Fixture()
            fixture.invalidateOnce = expected == "导出"
            defer { pool.release() }
            let result = try await execute(task, on: fixture, using: pool.take(search: false)) { step in
                print(task, step)
            }
            precondition(fixture.result == expected && fixture.executed == 1)
            precondition(fixture.observed >= (expected == "导出" ? 3 : 2))
            print(result, "✓", expected)
        }
    }
}
