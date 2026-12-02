import AVFoundation

/// 無音のオーディオを流し続ける。
///
/// iOS では、背面に回ったアプリは音を再生している間だけ動き続けられる（Background Modes の audio）。
/// 次の2つの用途で使う。
/// - イヤホン操作（`RemoteCommandController`）：Now Playing のアプリであり続けるため
/// - 筋トレ中（`VoiceAnnouncer`）：ほかのアプリを開いても、レストの時間計測と音声案内を止めないため
///
/// オーディオセッションの設定と開始は、呼び出す側で行う。
@MainActor
final class SilentAudioPlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var buffer: AVAudioPCMBuffer?

    var isPlaying: Bool { engine.isRunning && player.isPlaying }

    func start() throws {
        if buffer == nil {
            guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1),
                  let silent = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100) else {
                throw CocoaError(.featureUnsupported)
            }
            silent.frameLength = silent.frameCapacity
            if let channels = silent.floatChannelData {
                for channel in 0..<Int(format.channelCount) {
                    channels[channel].update(repeating: 0, count: Int(silent.frameLength))
                }
            }
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            buffer = silent
        }
        guard let buffer, !isPlaying else { return }
        if !engine.isRunning {
            try engine.start()
        }
        player.stop()
        player.scheduleBuffer(buffer, at: nil, options: .loops)
        player.play()
    }

    func stop() {
        player.stop()
        engine.stop()
    }
}
