import AppKit
import Combine
import OSLog

// Same Mini and FloatPanel as the desktop target. Both input methods submit one
// utterance to the same local execution path, without invoking the chat router.
@MainActor final class Assistant: ObservableObject {
    @Published var progress = "本机 SkyCUA · 准备中"
    private let log = Logger(subsystem: "local.tongmu.skycua.direct", category: "interaction")
    @Published var compact = true
    @Published var input = ""
    @Published var notice = ""
    @Published var listening = false
    @Published var recording = false
    @Published var transcript = ""
    @Published var voiceStatus = ""
    @Published var inputLevel = 0
    @Published var panelRun: Task<Void, Never>?
    var working: Bool { panelRun != nil }
    var expand: (() -> Void)?
    var prepare: (() -> Void)?
    var submit: ((String) -> Void)?
    private let voice = Voice()
    private var currentSpeech: AnyObject?
    @Published var setup: SetupStep?
    var setupAction: (() -> Void)?
    var shortcutAvailable = true
    private var pendingMeter = 0.0
    private var settings: String?

    init() {
        voice.preparing = { [weak self] message in self?.voiceStatus = message }
        voice.meter = { [weak self] level, hint in
            guard let self, self.listening else { return }
            self.inputLevel = Int(min(5, max(0, sqrt(Double(level)) * 27)))
            self.voiceStatus = hint
        }
        voice.partial = { [weak self] words in
            guard let self, self.listening else { return }
            self.transcript = words
        }
        voice.submit = { [weak self] words in
            guard let self, self.listening else { return }
            self.input = words
            self.send()
        }
        voice.ended = { [weak self] message in
            guard let self else { return }
            self.stopVoice()
            let pane = message.contains("未开启") || message.contains("未允许")
                ? (message.contains("麦克风") ? "Microphone" : "SpeechRecognition") : nil
            self.notify(message, settings: pane)
        }
    }

    func notify(_ text: String, settings: String? = nil) {
        self.settings = settings
        notice = text
    }

    func tapNotice() {
        guard let settings, let url = URL(string:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_" + settings) else {
            notify("")
            return
        }
        NSWorkspace.shared.open(url)
    }

    func primaryAction() {
        if working { cancelReply(); return }
        if listening || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            log.notice("voice control pressed")
            dictate()
        } else { send() }
    }

    func editText(_ value: String) {
        // The old field editor can post an empty change when the mic takes focus.
        guard !working, !listening, value != input else { return }
        if input.isEmpty && !value.isEmpty { prepare?() }
        input = value
        notify("")
    }

    func stopVoice() {
        if #available(macOS 26, *) { (currentSpeech as? Utterance)?.cancel() }
        currentSpeech = nil
        voice.stop()
        listening = false
        recording = false
        transcript = ""
    }

    func dictate() {
        if listening {
            if #available(macOS 26, *), let speech = currentSpeech as? Utterance { speech.finish() }
            else if !transcript.isEmpty { input = transcript; send() }
            else { stopVoice() }
            return
        }
        guard !working, input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        input = ""
        notify("")
        prepare?()
        listening = true
        voiceStatus = "准备中…"
        inputLevel = 0
        if #available(macOS 26, *) {
            let utterance = Utterance()
            bind(utterance)
            utterance.begin()
        } else {
            voice.begin { [weak self] in self?.recording = true }
        }
    }

    @available(macOS 26, *)
    func bind(_ utterance: Utterance) {
        listening = true
        currentSpeech = utterance
        utterance.status = { [weak self] message in self?.voiceStatus = message }
        utterance.meter = { [weak self] level in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if now < self.pendingMeter { return }
            self.pendingMeter = now + 0.085
            if !self.recording { self.recording = true }
            self.inputLevel = Int(min(5, max(0, sqrt(Double(level)) * 27)))
        }
        utterance.partial = { [weak self] text in self?.transcript = text }
        utterance.complete = { [weak self] text in
            guard let self, self.listening else { return }
            let command = text.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
            if ["取消录音", "停止语音", "停止监听"].contains(command) { self.stopVoice(); return }
            self.input = text
            self.send()
        }
        utterance.error = { [weak self] message in
            guard let self else { return }
            if !self.transcript.isEmpty { self.input = self.transcript }
            self.stopVoice()
            self.notify(message, settings: message.contains("允许使用麦克风") ? "Microphone" : nil)
        }
    }

    func send() {
        guard !working else { return }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        stopVoice()
        if text.count > 4096 { notify("请缩短指令再试"); return }
        submit?(text)
    }

    func cancelReply() { panelRun?.cancel() }
}
