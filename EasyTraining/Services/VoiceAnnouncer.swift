import AVFoundation
import os

/// 音声案内の読み上げ。
///
/// - イヤホン操作を使っていないとき（設定がオフ、または音楽の再生中）：
///   読み上げ中だけ音楽などの音量を下げ（ダッキング）、終わったら元に戻す。音楽は止めない
/// - イヤホン操作を使っているとき：`RemoteCommandController` が用意したオーディオセッションでそのまま話す
/// - VoiceOver を使っている場合は、VoiceOver の声と話す速さの設定に合わせる
@MainActor
final class VoiceAnnouncer: NSObject, AVSpeechSynthesizerDelegate {
    /// true のときはオーディオセッションを他（RemoteCommandController）が管理している
    var usesExclusiveSession = false {
        didSet {
            if usesExclusiveSession { duckingSessionActive = false }
        }
    }

    private let synthesizer = AVSpeechSynthesizer()
    private let voice: AVSpeechSynthesisVoice?
    /// 読み上げのためにこちらで開始したセッションが有効か
    private var duckingSessionActive = false
    /// 読み上げ後、少し待ってから音楽の音量を戻すためのタスク
    private var deactivationTask: Task<Void, Never>?
    nonisolated private let logger = Logger(subsystem: "EasyTraining", category: "Voice")

    override init() {
        // 端末に入っている日本語の声のうち、いちばん品質の高いものを使う
        voice = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == "ja-JP" }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: "ja-JP")
        super.init()
        synthesizer.delegate = self
        synthesizer.usesApplicationAudioSession = true
    }

    func speak(_ text: String) {
        guard !text.isEmpty else { return }
        deactivationTask?.cancel()
        deactivationTask = nil
        if !usesExclusiveSession {
            // 割り込みなどでセッションが止まっていることがあるため、毎回開始し直す
            activateDuckingSession()
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.prefersAssistiveTechnologySettings = true
        logger.debug("読み上げ: \(text, privacy: .public)")
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func activateDuckingSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers])
            try session.setActive(true)
            duckingSessionActive = true
        } catch {
            logger.error("読み上げ用のオーディオセッションを開始できませんでした: \(error.localizedDescription, privacy: .public)")
            // 音量を下げられなくても、読み上げだけはできるようにする
            do {
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try session.setActive(true)
                duckingSessionActive = true
            } catch {
                logger.error("読み上げ用のオーディオセッションを開始できませんでした（代替設定）: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// 読み上げが終わったら、少し待ってからセッションを止めて音楽の音量を戻す。
    /// 続けて読み上げるときに、途中で止めてしまわないよう間を空ける。
    private func scheduleDeactivation() {
        guard duckingSessionActive, !usesExclusiveSession else { return }
        deactivationTask?.cancel()
        deactivationTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self else { return }
            guard self.duckingSessionActive, !self.usesExclusiveSession, !self.synthesizer.isSpeaking else { return }
            self.duckingSessionActive = false
            do {
                try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            } catch {
                self.logger.error("読み上げ後にセッションを止められませんでした: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        logger.debug("読み上げ開始")
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.scheduleDeactivation() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.scheduleDeactivation() }
    }
}
