import Foundation
import Darwin

struct Stop: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct Action: Decodable {
    let kind: String
    let uncertainty: Double
    let x, y, x2, y2: Double?
    let amount: Int?
    let direction, key, combo, text: String?
    let clear, enter, select: Bool?

    func point(_ frame: CGRect, end: Bool = false) throws -> CGPoint {
        guard let u = end ? x2 : x, let v = end ? y2 : y,
              (0...999).contains(u), (0...999).contains(v) else {
            throw Stop("坐标无效，已停止")
        }
        return CGPoint(x: frame.minX + (frame.width - 1) * u / 999,
                       y: frame.minY + (frame.height - 1) * v / 999)
    }

    func repeats(_ previous: Action?) -> Bool {
        guard let previous, kind == previous.kind else { return false }
        switch kind {
        case "type": return text == previous.text
        case "key", "hotkey": return key == previous.key && combo == previous.combo
        case "scroll": return direction == previous.direction
        case "wait": return false
        default:
            return abs((x ?? -100) - (previous.x ?? -100)) < 12 &&
                   abs((y ?? -100) - (previous.y ?? -100)) < 12
        }
    }
}

// No listening socket, screenshot files, command evaluation, or shared history.
final class SkySession: @unchecked Sendable {
    private let child = Process(), input = Pipe(), output = Pipe(), lock = NSLock()
    private var closed = false
    private var search: Bool
    private var first = true
    init(search: Bool = false, worker: URL? = Bundle.main.url(forResource: "skycua_worker", withExtension: "py")) throws {
        self.search = search
        let fs = FileManager.default
        let root = fs.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SkyCUA")
        let python = root.appendingPathComponent("venv/bin/python")
        guard let worker, fs.isExecutableFile(atPath: python.path),
              fs.isReadableFile(atPath: root.appendingPathComponent("SkyCUA-27B-mlx-4bit/policy/model.safetensors").path)
        else { throw Stop("未找到本机 SkyCUA 27B 模型或运行环境") }
        child.executableURL = python
        child.arguments = ["-I", "-u", worker.path]
        child.environment = ["PATH": "/usr/bin:/bin", "HOME": fs.homeDirectoryForCurrentUser.path,
                             "LANG": "en_US.UTF-8", "TMPDIR": fs.temporaryDirectory.path]
        child.currentDirectoryURL = root
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        try child.run()
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    }

    // One command at a time. The main actor only reuses an idle worker
    // once its previous request has returned and its private state was cleared.
    var available: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !closed && child.isRunning
    }

    func startCommand(search: Bool) {
        self.search = search
        first = true
    }

    func clearHistory() {
        guard available else { return }
        do { try input.fileHandleForWriting.write(contentsOf: Data("{\"clear\":true}\n".utf8)) }
        catch { close() }
    }

    func close() {
        lock.lock()
        guard !closed else { lock.unlock(); return }
        closed = true
        lock.unlock()
        if child.isRunning { child.terminate() }
        try? input.fileHandleForWriting.close()
    }
    deinit { close() }

    private func exchange(_ image: Data, _ instruction: String, accepted: Bool) throws -> Action {
        guard image.count < 10_000_000 else { throw Stop("窗口图像过大，请缩小窗口") }
        var payload: [String: Any] = ["image": image.base64EncodedString(), "task": instruction,
                                    "accepted": accepted, "search": search, "reset": first]
        if search {
            guard let keywords = WebSearch.keywords(instruction) else { throw Stop("请确认搜索词") }
            payload["keywords"] = keywords
        }
        let data = try JSONSerialization.data(withJSONObject: payload)
        first = false
        try input.fileHandleForWriting.write(contentsOf: data + Data([10]))
        var reply = Data()
        let file = output.fileHandleForReading
        let limit = ProcessInfo.processInfo.systemUptime + (search ? 12 : 35)
        while reply.count < 65536 {
            let seconds = limit - ProcessInfo.processInfo.systemUptime
            var fd = pollfd(fd: file.fileDescriptor, events: Int16(POLLIN), revents: 0)
            guard seconds > 0, poll(&fd, 1, Int32(seconds * 1000)) > 0 else {
                throw Stop("本机推理超时，已停止")
            }
            let more = file.availableData
            if more.isEmpty { break }
            reply.append(more)
            if reply.last == 10 {
                if let result = try? JSONDecoder().decode(Action.self, from: reply) { return result }
                break
            }
        }
        throw Stop("本机模型未返回有效操作，已停止")
    }

    func predict(_ image: Data, _ instruction: String, accepted: Bool) async throws -> Action {
        try Task.checkCancellation()
        do {
            let action = try await withTaskCancellationHandler {
                try await Task.detached(priority: .userInitiated) {
                    try self.exchange(image, instruction, accepted: accepted)
                }.value
            } onCancel: { self.close() }
            try Task.checkCancellation()
            return action
        } catch {
            close()
            throw error
        }
    }
}

// A short idle timeout amortizes local model loading, without a background
// daemon, an open network port or retaining user inputs between commands.
@MainActor final class ModelCache {
    private var worker: SkySession?
    private var expiry: Task<Void, Never>?
    private let script: URL?
    init(worker: URL? = Bundle.main.url(forResource: "skycua_worker", withExtension: "py")) {
        script = worker
    }
    func warm() {
        if worker?.available != true { worker = try? SkySession(worker: script) }
        retireLater()
    }
    func take(search: Bool) throws -> SkySession {
        expiry?.cancel()
        if worker?.available != true { worker = try SkySession(worker: script) }
        guard let worker else { throw Stop("本机模型未就绪") }
        worker.startCommand(search: search)
        return worker
    }
    func release() {
        worker?.clearHistory()
        retireLater()
    }
    private func retireLater() {
        expiry?.cancel()
        expiry = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 75_000_000_000)
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }
    func stop() {
        expiry?.cancel()
        worker?.close()
        worker = nil
    }
}

// A stale prediction may be discarded only BEFORE an event is posted.
struct Refresh: Error { let hint: String }
@MainActor protocol Surface {
    func capture() async throws -> Data
    func perform(_ action: Action, for instruction: String) async throws
}

protocol Policy: AnyObject {
    func predict(_ image: Data, _ instruction: String, accepted: Bool) async throws -> Action
}
extension SkySession: Policy {}

@MainActor func execute(_ instruction: String, on surface: Surface, using model: Policy,
                        phase: (String) -> Void = { _ in }, progress: (Int) -> Void) async throws -> String {
    var previous: Action?
    var lastFrame: Data?
    var waits = 0, refreshes = 0, steps = 0
    var accepted = false
    while steps < 16 {
        try Task.checkCancellation()
        progress(steps + 1)
        do {
            let frame = try await surface.capture()
            phase(steps == 0 ? "正在判断操作" : "正在检查结果")
            let action = try await model.predict(frame, instruction, accepted: accepted)
            try Task.checkCancellation()
            accepted = false
            switch action.kind {
            case "done": return previous == nil ? "模型判断无需操作" : "已完成"
            case "fail": throw Stop("没找到下一步，换个说法再试")
            default: break
            }
            guard (0..<0.8).contains(action.uncertainty) else {
                throw Refresh(hint: "未看清目标，请保持窗口可见")
            }
            if action.repeats(previous) && (frame == lastFrame || ["type", "click", "double_click",
                "triple_click", "right_click", "hotkey", "hover", "drag"].contains(action.kind)
                || action.key == "Enter") {
                return "已执行过该操作，未重复点击或输入"
            }
            if action.kind == "wait" {
                phase("等待页面响应")
                waits += 1
                guard waits < 5 else { throw Stop("页面仍在加载，请稍后再试") }
            } else {
                waits = 0
                let verbs = ["click":"点击","double_click":"双击","right_click":"右击","type":"输入",
                             "scroll":"滚动","drag":"拖动","hotkey":"使用快捷键","key":"按键","hover":"移动指针"]
                phase("正在" + (verbs[action.kind] ?? "执行"))
                try await surface.perform(action, for: instruction)
                previous = action
                lastFrame = frame
            }
            accepted = true
            refreshes = 0
            steps += 1
            try await Task.sleep(nanoseconds: action.kind == "wait" ? 1_200_000_000 : 500_000_000)
        } catch let retry as Refresh {
            // Don't append a discarded action to model history or count it as a step.
            phase("重新定位窗口")
            refreshes += 1
            guard refreshes <= 3 else { throw Stop(retry.hint) }
            try await Task.sleep(nanoseconds: UInt64(refreshes) * 350_000_000)
        }
    }
    return "已执行 16 步，请核对进度"
}
