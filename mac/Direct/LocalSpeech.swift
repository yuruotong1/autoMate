import Speech
import AVFoundation
import OSLog

// Apple on-device Chinese transcription. Accept the same mono PCM buffers
// from the Mac microphone and the offline voice regression test.
@available(macOS 26, *)
@MainActor final class LocalSpeech {
    private let transcriber = SpeechTranscriber(locale: Locale(identifier: "zh_CN"),
                                                preset: .progressiveTranscription)
    private lazy var analyzer = SpeechAnalyzer(modules: [transcriber])
    private var reader: Task<Void, Never>?
    private var converter: AVAudioConverter?
    private var format: AVAudioFormat?
    private let feed = AsyncStream<AnalyzerInput>.makeStream()
    private var text = ""
    private var final = ""
    private var failure: Error?
    var partial: ((String) -> Void)?

    func start() async throws {
        guard SpeechTranscriber.isAvailable,
              await SpeechTranscriber.installedLocales.contains(where: {
                  $0.identifier.replacingOccurrences(of: "-", with: "_").hasPrefix("zh_CN")
              }), let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        else { throw Stop("请先在系统听写中添加普通话") }
        try Task.checkCancellation()
        format = target
        try await analyzer.prepareToAnalyze(in: target)
        try Task.checkCancellation()
        reader = Task { [weak self, transcriber] in
            do {
                for try await part in transcriber.results {
                    guard let self, !Task.isCancelled else { return }
                    let value = self.final + String(part.text.characters)
                    if part.isFinal { self.final = value }
                    self.text = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !self.text.isEmpty { self.partial?(self.text) }
                }
            } catch { self?.failure = error }
        }
        try await analyzer.start(inputSequence: feed.stream)
    }

    func append(_ pcm: AVAudioPCMBuffer) throws {
        if let failure { throw failure }
        guard let target = format, pcm.frameLength > 0 else { return }
        if pcm.format == target {
            feed.continuation.yield(AnalyzerInput(buffer: pcm))
            return
        }
        if converter?.inputFormat != pcm.format {
            converter = AVAudioConverter(from: pcm.format, to: target)
            converter?.primeMethod = .none
        }
        let capacity = AVAudioFrameCount(ceil(Double(pcm.frameLength) * target.sampleRate / pcm.format.sampleRate)) + 16
        guard let converter, let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity)
        else { throw Stop("请检查麦克风的音频格式") }
        var supplied = false
        var error: NSError?
        let state = converter.convert(to: output, error: &error) { _, status in
            if supplied { status.pointee = .noDataNow; return nil }
            supplied = true
            status.pointee = .haveData
            return pcm
        }
        if let error { throw error }
        guard state != .error else { throw Stop("无法读取麦克风音频") }
        if output.frameLength > 0 { feed.continuation.yield(AnalyzerInput(buffer: output)) }
    }

    func finish() async throws -> String {
        feed.continuation.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        await reader?.value
        if let failure { throw failure }
        return text
    }

    func cancel() {
        feed.continuation.finish()
        reader?.cancel()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}

// One explicit recording per command. A second tap ends the utterance and
// submits its final words. Escape cancels it without sending anything.
@available(macOS 26, *)
@MainActor final class Utterance {
    private let log = Logger(subsystem: "local.tongmu.skycua.direct", category: "mic")
    private lazy var speech = LocalSpeech()
    private var prepared = false
    private var watchdog: Task<Void,Never>?
    private var mic: Microphone?
    private var job: Task<Void, Never>?
    private var clock: Task<Void, Never>?
    private var closing = false
    private var cancelled = false
    private var started = 0.0, lastVoice = 0.0, lastWords = 0.0, lastAudio = 0.0
    private var draft = ""
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    var status: ((String) -> Void)?
    var meter: ((Float) -> Void)?
    var partial: ((String) -> Void)?
    var complete: ((String) -> Void)?
    var error: ((String) -> Void)?

    func begin() {
        // Request permission from the button event, before creating the analyzer.
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: authorized()
        case .notDetermined:
            status?("请在弹窗中允许麦克风")
            log.notice("requesting audio input")
            timeout(30, message: "点此允许使用麦克风")
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] allowed in
                DispatchQueue.main.async {
                    guard let self, !self.cancelled else { return }
                    if allowed { self.authorized() }
                    else { self.fail("点此允许使用麦克风") }
                }
            }
        default: fail("点此允许使用麦克风")
        }
    }

    private func timeout(_ seconds: UInt64, message: String) {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            if !Task.isCancelled { self?.fail(message) }
        }
    }

    private func authorized() {
        log.notice("audio input authorized")
        timeout(12, message: "听写启动超时，请重试")
        job = Task { [weak self] in
            guard let self else { return }
            do {
                self.status?("正在准备中文听写…")
                try await self.start()
                guard !Task.isCancelled else { return }
                let mic = Microphone(audio: { [weak self] pcm in
                    DispatchQueue.main.async { self?.receive(pcm) }
                }, error: { [weak self] message in
                    DispatchQueue.main.async { self?.fail(message) }
                })
                self.mic = mic
                self.watchdog?.cancel()
                mic.start()
                self.status?("请说话，说完自动执行")
                self.clock = Task { [weak self] in
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 140_000_000)
                        guard let self, !Task.isCancelled, !self.closing else { return }
                        self.tick()
                    }
                }
            } catch { self.fail((error as? Stop)?.errorDescription ?? "中文听写未就绪，请重试") }
        }
    }

    func start() async throws {
        prepared = true
        speech.partial = { [weak self] value in
            guard let self, !self.cancelled else { return }
            if value != self.draft { self.lastWords = self.now }
            self.draft = value
            self.partial?(value)
        }
        try await speech.start()
        started = now
    }

    func receive(_ pcm: AVAudioPCMBuffer) {
        guard !cancelled, !closing else { return }
        if lastAudio == 0 { log.notice("first PCM frame received") }
        lastAudio = now
        if let samples = pcm.floatChannelData?[0], pcm.frameLength > 0 {
            var power: Float = 0
            let n = Int(pcm.frameLength)
            for i in stride(from: 0, to: n, by: 8) { power += samples[i] * samples[i] }
            let rms = sqrt(power / Float((n + 7) / 8))
            if rms > 0.008 { lastVoice = now }
            meter?(rms)
        }
        do { try speech.append(pcm) }
        catch { fail("音频识别中断，请重试") }
    }

    private func tick() {
        let t = now
        if !draft.isEmpty && (t - max(lastWords, lastVoice) > 1.05 || t - lastWords > 3.2) {
            finish()
        } else if t - max(started, lastAudio) > 5 {
            fail("未收到声音，请检查输入设备")
        } else if t - started > 45 {
            finish()
        } else if draft.isEmpty && t - started > 6 {
            status?("正在听，点一下结束")
        }
    }

    func finish() {
        guard !closing, !cancelled else { return }
        if started == 0 { fail("已取消录音"); return }
        closing = true
        timeout(8, message: "听写未完成，请重试")
        stopInput()
        job = Task { [weak self] in
            guard let self else { return }
            do {
                let words = try await self.speech.finish()
                guard !self.cancelled else { return }
                if words.isEmpty { self.error?("没听清，请再说一次") }
                else { self.complete?(words) }
            } catch { self.fail("听写中断，请重试") }
        }
    }

    private func fail(_ message: String) {
        if !cancelled { log.error("voice error: \(message, privacy: .public)"); error?(message) }
    }

    private func stopInput() {
        clock?.cancel()
        mic?.stop()
        mic = nil
    }

    func cancel() {
        cancelled = true
        stopInput()
        job?.cancel()
        watchdog?.cancel()
        if prepared { speech.cancel() }
    }
}
