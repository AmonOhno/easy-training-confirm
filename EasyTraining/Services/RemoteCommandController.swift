import AVFoundation
import MediaPlayer
import os

/// イヤホン（AirPods などのワイヤレスイヤホン）のボタン操作。
enum RemoteCommand: Sendable, Equatable {
    /// 1回押し（再生・一時停止・再生/一時停止の切り替え）
    case primary
    /// 2回押し（次の曲）
    case nextTrack
    /// 3回押し（前の曲）
    case previousTrack
}

/// 1回のボタン操作で複数の命令が届いたときに、1つにまとめる。
///
/// イヤホンや iOS のバージョンによっては、1回押しただけで「再生/一時停止の切り替え」と
/// 「再生」（または「一時停止」）の両方が届くことがある。両方を実行すると
/// 「開始してすぐ一時停止」「一時停止してすぐ再開」になってしまうため、
/// 同じ種類の操作が短い間隔で続いたら、2つ目以降を無視する。
struct RemoteCommandDebouncer: Sendable {
    /// この秒数以内に届いた同じ種類の操作は無視する
    var interval: TimeInterval = 1.0
    private var lastAccepted: [RemoteCommand: Date] = [:]

    init(interval: TimeInterval = 1.0) {
        self.interval = interval
    }

    /// 操作を実行してよければ true を返す。
    mutating func accept(_ command: RemoteCommand, at time: Date) -> Bool {
        if let last = lastAccepted[command], time.timeIntervalSince(last) < interval {
            return false
        }
        lastAccepted[command] = time
        return true
    }
}

/// イヤホンのボタン操作を受け取る。
///
/// iOS では、イヤホンのボタン操作は「いま再生中（Now Playing）のアプリ」にだけ届く。
/// そのため、このアプリを Now Playing のアプリにする必要があり、次のことを行う。
/// 1. 他のアプリと混ぜない（non-mixable）オーディオセッションを開始する
/// 2. 無音のオーディオを流し続け、Now Playing のアプリであり続ける
/// 3. MPRemoteCommandCenter で再生・一時停止・次へ・前へのボタン操作を受け取る
///
/// 1 によってほかのアプリの音楽は止まるため、音楽を再生中のときは `activate()` を呼ばない
/// （呼ぶかどうかは RunTracker が決める）。また、使っている途中にほかのアプリが
/// 再生を始めた（割り込まれた）ときは、すぐに操作を手放して音楽に譲る。
@MainActor
final class RemoteCommandController {
    var onCommand: ((RemoteCommand) -> Void)?
    /// 割り込みなどで、有効・無効が外から切り替わったときに呼ばれる
    var onActiveChanged: ((Bool) -> Void)?
    private(set) var isActive = false

    /// ほかのアプリ（音楽など）が再生中か
    static var isOtherAudioPlaying: Bool {
        AVAudioSession.sharedInstance().isOtherAudioPlaying
    }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var silentBuffer: AVAudioPCMBuffer?
    private var registeredTargets: [(command: MPRemoteCommand, token: Any)] = []
    private var interruptionObserver: (any NSObjectProtocol)?
    private var debouncer = RemoteCommandDebouncer()
    private let logger = Logger(subsystem: "EasyTraining", category: "RemoteCommand")

    func activate() {
        guard !isActive else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            try startSilentAudio()
        } catch {
            logger.error("イヤホン操作を開始できませんでした: \(error.localizedDescription, privacy: .public)")
            return
        }
        registerCommands()
        observeInterruptions()
        isActive = true
        logger.debug("イヤホン操作を開始")
    }

    func deactivate() {
        guard isActive else { return }
        stopControlling()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        logger.debug("イヤホン操作を終了")
    }

    /// ロック画面やコントロールセンターに表示する内容を更新する。
    func updateNowPlaying(title: String, detail: String, isPlaying: Bool) {
        guard isActive else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: detail,
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
    }

    private func stopControlling() {
        isActive = false
        player.stop()
        engine.stop()
        unregisterCommands()
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
            self.interruptionObserver = nil
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: 無音オーディオ

    private func startSilentAudio() throws {
        if silentBuffer == nil {
            guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100) else {
                throw CocoaError(.featureUnsupported)
            }
            buffer.frameLength = buffer.frameCapacity
            if let channels = buffer.floatChannelData {
                for channel in 0..<Int(format.channelCount) {
                    channels[channel].update(repeating: 0, count: Int(buffer.frameLength))
                }
            }
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            silentBuffer = buffer
        }
        guard let silentBuffer else { return }
        if !engine.isRunning {
            try engine.start()
        }
        player.scheduleBuffer(silentBuffer, at: nil, options: .loops)
        player.play()
    }

    /// ほかのアプリ（音楽・電話など）に割り込まれたら、イヤホン操作を手放してそちらに譲る。
    /// 再び取り戻すのは、アプリを開き直したときやランの開始・終了時（RunTracker が判断する）。
    private func yieldToInterruption() {
        guard isActive else { return }
        logger.debug("ほかのアプリの再生に割り込まれたため、イヤホン操作を手放す")
        stopControlling()
        onActiveChanged?(false)
    }

    private func observeInterruptions() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard rawType == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in self?.yieldToInterruption() }
        }
    }

    // MARK: ボタン操作

    private func registerCommands() {
        let center = MPRemoteCommandCenter.shared()
        // 再生・一時停止・切り替えは、どれも「1回押し」として扱う
        register(center.togglePlayPauseCommand, name: "togglePlayPause", as: .primary)
        register(center.playCommand, name: "play", as: .primary)
        register(center.pauseCommand, name: "pause", as: .primary)
        register(center.nextTrackCommand, name: "nextTrack", as: .nextTrack)
        register(center.previousTrackCommand, name: "previousTrack", as: .previousTrack)
    }

    private func register(_ command: MPRemoteCommand, name: String, as value: RemoteCommand) {
        command.isEnabled = true
        // ハンドラはメインスレッド以外から呼ばれることもあるため @Sendable にして、メインアクターへ渡す。
        // 届いた時刻はここで記録し、まとめる判定に使う
        let token = command.addTarget { @Sendable [weak self] _ in
            let receivedAt = Date()
            Task { @MainActor in self?.receive(value, name: name, at: receivedAt) }
            return .success
        }
        registeredTargets.append((command: command, token: token))
    }

    private func receive(_ command: RemoteCommand, name: String, at time: Date) {
        guard debouncer.accept(command, at: time) else {
            logger.debug("イヤホン操作 \(name, privacy: .public) は直前の操作と重複するため無視")
            return
        }
        logger.debug("イヤホン操作 \(name, privacy: .public) を実行")
        onCommand?(command)
    }

    private func unregisterCommands() {
        for target in registeredTargets {
            target.command.removeTarget(target.token)
            target.command.isEnabled = false
        }
        registeredTargets.removeAll()
    }
}
