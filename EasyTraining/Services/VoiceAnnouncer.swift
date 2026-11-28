import AVFoundation

/// 音声案内の読み上げ。
///
/// - イヤホン操作を使っていないとき（設定がオフ、または音楽の再生中）：読み上げ中だけ音楽などの音量を下げ（ダッキング）、終わったら元に戻す
/// - イヤホン操作を使っているとき：`RemoteCommandController` が用意したオーディオセッションでそのまま話す
/// - VoiceOver を使っている場合は、VoiceOver の声と話す速さの設定に合わせる
@MainActor
final class VoiceAnnouncer: NSObject, AVSpeechSynthesizerDelegate {
    /// true のときはオーディオセッションを他（RemoteCommandController）が管理している
    var usesExclusiveSession = false

    private let synthesizer = AVSpeechSynthesizer()
    private let voice: AVSpeechSynthesisVoice?
    private var activatedSessionForSpeech = false

    override init() {
        // 端末に入っている日本語の声のうち、いちばん品質の高いものを使う
        voice = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == "ja-JP" }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: "ja-JP")
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String) {
        guard !text.isEmpty else { return }
        if !usesExclusiveSession && !activatedSessionForSpeech {
            activateDuckingSession()
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.prefersAssistiveTechnologySettings = true
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func activateDuckingSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playback,
                mode: .voicePrompt,
                options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers]
            )
            try session.setActive(true)
            activatedSessionForSpeech = true
        } catch {
            print("VoiceAnnouncer: オーディオセッションを開始できませんでした: \(error)")
        }
    }

    private func deactivateIfIdle() {
        guard activatedSessionForSpeech, !synthesizer.isSpeaking else { return }
        activatedSessionForSpeech = false
        guard !usesExclusiveSession else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.deactivateIfIdle() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.deactivateIfIdle() }
    }
}
