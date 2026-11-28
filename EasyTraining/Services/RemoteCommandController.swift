import AVFoundation
import MediaPlayer

/// イヤホン（AirPods などのワイヤレスイヤホン）のボタン操作。
enum RemoteCommand: Sendable {
    /// 1回押し
    case togglePlayPause
    case play
    case pause
    /// 2回押し
    case nextTrack
    /// 3回押し
    case previousTrack
}

/// イヤホンのボタン操作を受け取る。
///
/// iOS では、イヤホンのボタン操作は「いま再生中（Now Playing）のアプリ」にだけ届く。
/// そのため、このアプリを Now Playing のアプリにする必要があり、次のことを行う。
/// 1. 他のアプリと混ぜない（non-mixable）オーディオセッションを開始する
///    → 音楽アプリなどの再生は止まる（iOS の仕様）
/// 2. 無音のオーディオを流し続け、Now Playing のアプリであり続ける
/// 3. MPRemoteCommandCenter で再生・一時停止・次へ・前へのボタン操作を受け取る
@MainActor
final class RemoteCommandController {
    var onCommand: ((RemoteCommand) -> Void)?
    private(set) var isActive = false

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var silentBuffer: AVAudioPCMBuffer?
    private var registeredTargets: [(command: MPRemoteCommand, token: Any)] = []
    private var interruptionObserver: (any NSObjectProtocol)?

    func activate() {
        guard !isActive else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            try startSilentAudio()
        } catch {
            print("RemoteCommandController: 開始できませんでした: \(error)")
            return
        }
        registerCommands()
        observeInterruptions()
        isActive = true
    }

    func deactivate() {
        guard isActive else { return }
        isActive = false
        player.stop()
        engine.stop()
        unregisterCommands()
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
            self.interruptionObserver = nil
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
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

    private func restartAfterInterruption() {
        guard isActive else { return }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            player.stop()
            try startSilentAudio()
        } catch {
            print("RemoteCommandController: 割り込みのあとに再開できませんでした: \(error)")
        }
    }

    private func observeInterruptions() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard rawType == AVAudioSession.InterruptionType.ended.rawValue else { return }
            Task { @MainActor in self?.restartAfterInterruption() }
        }
    }

    // MARK: ボタン操作

    private func registerCommands() {
        let center = MPRemoteCommandCenter.shared()
        register(center.togglePlayPauseCommand, as: .togglePlayPause)
        register(center.playCommand, as: .play)
        register(center.pauseCommand, as: .pause)
        register(center.nextTrackCommand, as: .nextTrack)
        register(center.previousTrackCommand, as: .previousTrack)
    }

    private func register(_ command: MPRemoteCommand, as value: RemoteCommand) {
        command.isEnabled = true
        // ハンドラはメインスレッド以外から呼ばれることもあるため @Sendable にして、メインアクターへ渡す
        let token = command.addTarget { @Sendable [weak self] _ in
            Task { @MainActor in self?.onCommand?(value) }
            return .success
        }
        registeredTargets.append((command: command, token: token))
    }

    private func unregisterCommands() {
        for target in registeredTargets {
            target.command.removeTarget(target.token)
            target.command.isEnabled = false
        }
        registeredTargets.removeAll()
    }
}
