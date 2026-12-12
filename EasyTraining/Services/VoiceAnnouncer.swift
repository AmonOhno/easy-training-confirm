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
///
/// オーディオセッションの切り替え（止めて設定し直す）は時間がかかり、背面では失敗することもある
/// （失敗すると iOS にアプリを止められる）。そのため、
/// - 「音量を下げる」状態に入ったら、読み上げが途切れてしばらくたつまでその状態を保つ
///   （カウントダウンのように続けて読み上げるときに、案内が遅れないようにする）
/// - 筋トレ中にほかのアプリを前面にしているあいだは、セッションを切り替えず、
///   ほかのアプリの音量を下げないまま、混ぜて読み上げる
@MainActor
final class VoiceAnnouncer: NSObject, AVSpeechSynthesizerDelegate {
    /// こちらで開始しているオーディオセッションの状態
    private enum SessionMode: Equatable {
        /// 開始していない（または RemoteCommandController が管理している）
        case none
        /// ほかのアプリの音と混ぜるだけ（筋トレ中、読み上げていないとき）
        case mixOnly
        /// ほかのアプリの音量を下げる（読み上げ中と、その直後）
        case ducking
    }

    /// 読み上げが途切れてから、音量を元に戻すまでの時間。
    /// カウントダウン（1秒おき）からステップ開始の案内まで、音量を下げたまま続けて読み上げられる長さにする
    static let restoreVolumeDelay: Duration = .milliseconds(2500)

    /// true のときはオーディオセッションを他（RemoteCommandController）が管理している
    var usesExclusiveSession = false {
        didSet {
            guard oldValue != usesExclusiveSession else { return }
            if usesExclusiveSession {
                // RemoteCommandController の無音で動き続けるので、こちらの無音は止める
                deactivationTask?.cancel()
                silence.stop()
                mode = .none
            } else {
                updateKeepAlive()
            }
        }
    }

    /// このアプリが前面にあるか
    var isAppInForeground = true {
        didSet {
            guard oldValue != isAppInForeground else { return }
            if !isAppInForeground, keepsAppAlive, !usesExclusiveSession, mode == .ducking, !synthesizer.isSpeaking {
                // 背面に回るこのタイミングで、音量を戻して混ぜるだけの設定にしておく
                // （このあと背面にいるあいだは、セッションを切り替えない）
                deactivationTask?.cancel()
                enterMixOnly(restoresVolume: true)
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
    private var mode: SessionMode = .none
    /// 読み上げが途切れたあと、音量を戻すためのタスク
    private var deactivationTask: Task<Void, Never>?
    /// 読み上げを頼んだ時刻（実際に話し始めるまでの遅れをログに出すため）
    private var requestedAt: [ObjectIdentifier: Date] = [:]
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

    /// - Parameter interrupting: true なら、読み上げ中・読み上げ待ちの案内を打ち切ってすぐに話す
    ///   （ステップ開始の案内が、古い案内のあとに遅れて流れないようにする）
    func speak(_ text: String, interrupting: Bool = false) {
        guard !text.isEmpty else { return }
        deactivationTask?.cancel()
        deactivationTask = nil
        if !usesExclusiveSession {
            if keepsAppAlive && !isAppInForeground {
                // ほかのアプリが前面：セッションは切り替えず、混ぜたまますぐに読み上げる
                if mode == .none { enterMixOnly() }
            } else if mode != .ducking {
                enterDucking()
            }
        }
        if interrupting && synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.prefersAssistiveTechnologySettings = true
        requestedAt[ObjectIdentifier(utterance)] = .now
        logger.debug("読み上げを依頼: \(text, privacy: .public)")
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    // MARK: オーディオセッション

    /// ほかのアプリの音量を下げる設定にする。
    private func enterDucking() {
        let session = AVAudioSession.sharedInstance()
        if mode == .mixOnly {
            // 「混ぜるだけ」から切り替えるため、いったん止めてから開始し直す（読み上げ中には来ない）
            silence.stop()
            try? session.setActive(false)
        }
        do {
            try session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            logger.error("読み上げ用のオーディオセッションを開始できませんでした: \(error.localizedDescription, privacy: .public)")
            // 音量を下げられなくても、読み上げだけはできるようにする
            do {
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try session.setActive(true)
            } catch {
                logger.error("読み上げ用のオーディオセッションを開始できませんでした（代替設定）: \(error.localizedDescription, privacy: .public)")
            }
        }
        mode = .ducking
        if keepsAppAlive {
            startSilence()
        }
    }

    /// ほかのアプリの音量を戻し、混ぜるだけの設定で無音を流し続ける（筋トレ中）。
    /// - Parameter restoresVolume: ほかのアプリの音量を戻すため、セッションをいったん止めるか（既定：前面にいるときだけ）
    private func enterMixOnly(restoresVolume: Bool? = nil) {
        let session = AVAudioSession.sharedInstance()
        if mode != .none && (restoresVolume ?? isAppInForeground) {
            // 止めると、ほかのアプリの音量が元に戻る。
            // 背面では止めない（止めたあとに開始し直せないと、アプリが止まってしまうため）
            silence.stop()
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            mode = .mixOnly
            startSilence()
        } catch {
            mode = .none
            logger.error("背面で動き続けるためのオーディオセッションを開始できませんでした: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// こちらのセッションを止める（ほかのアプリの音量も元に戻る）。
    private func leaveSession() {
        silence.stop()
        guard mode != .none else { return }
        mode = .none
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            logger.error("セッションを止められませんでした: \(error.localizedDescription, privacy: .public)")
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
        switch (keepsAppAlive, mode) {
        case (true, .none):
            enterMixOnly()
        case (false, .mixOnly):
            leaveSession()
        default:
            // 音量を下げている最中は、読み上げが途切れたあとの切り替え（scheduleDeactivation）に任せる
            break
        }
    }

    /// 読み上げが途切れたら、しばらく待ってから音量を戻す。
    private func scheduleDeactivation() {
        guard mode == .ducking, !usesExclusiveSession, !synthesizer.isSpeaking else { return }
        deactivationTask?.cancel()
        deactivationTask = Task { [weak self] in
            try? await Task.sleep(for: Self.restoreVolumeDelay)
            guard !Task.isCancelled, let self else { return }
            guard self.mode == .ducking, !self.usesExclusiveSession, !self.synthesizer.isSpeaking else { return }
            if self.keepsAppAlive {
                // 筋トレ中は、音量を戻したあとも「混ぜるだけ」の設定で動き続ける
                self.enterMixOnly()
            } else {
                self.leaveSession()
            }
        }
    }

    private func logStart(id: ObjectIdentifier, text: String, at date: Date) {
        guard let requested = requestedAt.removeValue(forKey: id) else { return }
        let delay = date.timeIntervalSince(requested)
        logger.debug("読み上げ開始（依頼からの遅れ \(delay, format: .fixed(precision: 2))秒）: \(text, privacy: .public)")
    }

    // MARK: AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        let text = utterance.speechString
        let startedAt = Date.now
        Task { @MainActor in self.logStart(id: id, text: text, at: startedAt) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.scheduleDeactivation() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            self.requestedAt.removeValue(forKey: id)
            self.scheduleDeactivation()
        }
    }
}
