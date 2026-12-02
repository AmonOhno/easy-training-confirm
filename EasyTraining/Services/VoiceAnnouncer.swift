import AVFoundation
import os

/// 音声案内の読み上げ。
///
/// - イヤホン操作を使っていないとき（設定がオフ、または音楽の再生中）：
///   読み上げ中だけ音楽などの音量を下げ（ダッキング）、終わったら元に戻す。音楽は止めない
/// - イヤホン操作を使っているとき：`RemoteCommandController` が用意したオーディオセッションでそのまま話す
/// - `keepsAppAlive` が true のとき（筋トレ中）：ほかのアプリの音と混ぜて無音を流し続け、
///   YouTube などほかのアプリを開いても、このアプリが止まらないようにする
/// - VoiceOver を使っている場合は、VoiceOver の声と話す速さの設定に合わせる
@MainActor
final class VoiceAnnouncer: NSObject, AVSpeechSynthesizerDelegate {
    /// true のときはオーディオセッションを他（RemoteCommandController）が管理している
    var usesExclusiveSession = false {
        didSet {
            guard oldValue != usesExclusiveSession else { return }
            if usesExclusiveSession {
                // RemoteCommandController の無音で動き続けるので、こちらの無音は止める
                duckingSessionActive = false
                silence.stop()
            } else {
                updateKeepAlive()
            }
        }
    }

    /// 背面でもアプリを動かし続けるか（筋トレ中）
    var keepsAppAlive = false {
        didSet {
            guard oldValue != keepsAppAlive else { return }
            updateKeepAlive()
        }
    }

    private let synthesizer = AVSpeechSynthesizer()
    private let voice: AVSpeechSynthesisVoice?
    private let silence = SilentAudioPlayer()
    /// 読み上げのためにこちらで開始したセッション（音量を下げる設定）が有効か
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

    // MARK: オーディオセッション

    /// 読み上げ用：ほかのアプリの音量を下げる設定で開始する。
    private func activateDuckingSession() {
        let session = AVAudioSession.sharedInstance()
        let wasKeepingAlive = silence.isPlaying
        if wasKeepingAlive {
            // 「混ぜるだけ」から「音量を下げる」に切り替えるため、いったん止めてから開始し直す
            silence.stop()
            try? session.setActive(false)
        }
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
        if keepsAppAlive {
            startSilence()
        }
    }

    /// 背面で動き続けるため：ほかのアプリの音と混ぜるだけ（音量は下げない）の設定で無音を流す。
    private func activateKeepAliveSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            startSilence()
        } catch {
            logger.error("背面で動き続けるためのオーディオセッションを開始できませんでした: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func startSilence() {
        do {
            try silence.start()
        } catch {
            logger.error("無音の再生を開始できませんでした: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func updateKeepAlive() {
        guard !usesExclusiveSession else { return }
        if keepsAppAlive {
            // 読み上げ中なら、読み上げの終わりに切り替える
            if !synthesizer.isSpeaking && !duckingSessionActive {
                activateKeepAliveSession()
            }
        } else {
            silence.stop()
            if !synthesizer.isSpeaking && !duckingSessionActive {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    /// 読み上げが終わったら、少し待ってから音楽の音量を戻す。
    /// 続けて読み上げるときに、途中で止めてしまわないよう間を空ける。
    private func scheduleDeactivation() {
        guard duckingSessionActive, !usesExclusiveSession else { return }
        deactivationTask?.cancel()
        deactivationTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self else { return }
            guard self.duckingSessionActive, !self.usesExclusiveSession, !self.synthesizer.isSpeaking else { return }
            self.duckingSessionActive = false
            self.silence.stop()
            do {
                // 止めると、ほかのアプリの音量が元に戻る
                try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            } catch {
                self.logger.error("読み上げ後にセッションを止められませんでした: \(error.localizedDescription, privacy: .public)")
            }
            if self.keepsAppAlive {
                // 筋トレ中は、音量を戻したあとも「混ぜるだけ」の設定で動き続ける
                self.activateKeepAliveSession()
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
