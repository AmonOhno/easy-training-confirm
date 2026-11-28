import CoreLocation
import Foundation
import SwiftUI

/// フリーランの計測を取りまとめる。
/// GPS（CoreLocation）・1秒ごとのタイマー・音声案内・イヤホン操作を `RunRecorder` につなぐ。
@MainActor
@Observable
final class RunTracker {
    enum LocationStatus: Equatable {
        case unknown
        case authorized
        case denied
    }

    // MARK: 画面から参照する状態

    private(set) var recorder: RunRecorder
    private(set) var locationStatus: LocationStatus = .unknown
    /// 終了したランの記録（保存するか破棄するまで保持）
    private(set) var finishedSession: RunSession?
    /// いまイヤホンのボタンでこのアプリを操作できるか
    /// （設定がオンでも、音楽の再生中は音楽を優先するため false になる）
    private(set) var isEarphoneControlActive = false
    /// 計測画面を表示するか
    var isSessionPresented = false

    var state: RunRecorder.State { recorder.state }

    func snapshot(at date: Date = .now) -> RunRecorder.Snapshot {
        recorder.snapshot(at: date)
    }

    // MARK: 設定（UserDefaults に保存）

    /// イヤホンのボタンで操作する
    var earphoneControlEnabled: Bool {
        didSet {
            defaults.set(earphoneControlEnabled, forKey: Keys.earphoneControl)
            updateAudioRouting()
        }
    }

    /// 距離の読み上げ間隔（m、0 でオフ）。次のランから反映
    var distanceAnnouncementMeters: Double {
        didSet { defaults.set(distanceAnnouncementMeters, forKey: Keys.distanceAnnouncement) }
    }

    /// 時間の読み上げ間隔（秒、0 でオフ）。次のランから反映
    var timeAnnouncementSeconds: Double {
        didSet { defaults.set(timeAnnouncementSeconds, forKey: Keys.timeAnnouncement) }
    }

    // MARK: 内部

    private enum Keys {
        static let earphoneControl = "earphoneControlEnabled"
        static let distanceAnnouncement = "distanceAnnouncementMeters"
        static let timeAnnouncement = "timeAnnouncementSeconds"
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let announcer = VoiceAnnouncer()
    @ObservationIgnored private let remote = RemoteCommandController()
    @ObservationIgnored private var locationTask: Task<Void, Never>?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var serviceSession: CLServiceSession?
    @ObservationIgnored private var backgroundSession: CLBackgroundActivitySession?
    @ObservationIgnored private var isInForeground = true

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Keys.earphoneControl: true,
            Keys.distanceAnnouncement: 1000.0,
            Keys.timeAnnouncement: 300.0,
        ])
        earphoneControlEnabled = defaults.bool(forKey: Keys.earphoneControl)
        distanceAnnouncementMeters = defaults.double(forKey: Keys.distanceAnnouncement)
        timeAnnouncementSeconds = defaults.double(forKey: Keys.timeAnnouncement)
        recorder = RunRecorder()
        remote.onCommand = { [weak self] command in self?.handle(command) }
        // 使っている途中で音楽などに割り込まれたら、音楽に譲る（読み上げは音量を下げる方式に戻す）
        remote.onActiveChanged = { [weak self] _ in self?.syncAudioState() }
    }

    // MARK: 操作

    /// 位置情報の利用許可を（まだなら）求める。ラン画面を開いたときに呼ぶ。
    func prepareLocation() {
        if serviceSession == nil {
            serviceSession = CLServiceSession(authorization: .whenInUse)
        }
    }

    func start() {
        guard recorder.state == .idle else { return }
        finishedSession = nil
        recorder = RunRecorder(settings: .init(
            distanceAnnouncementMeters: distanceAnnouncementMeters,
            timeAnnouncementSeconds: timeAnnouncementSeconds
        ))
        prepareLocation()
        // 画面をロックしても計測を続ける（前面にいる間に開始する必要がある）
        backgroundSession = CLBackgroundActivitySession()
        apply(recorder.start(at: .now))
        isSessionPresented = true
        startLocationUpdates()
        startTicking()
        updateAudioRouting()
    }

    func pause() {
        apply(recorder.pause(at: .now))
    }

    func resume() {
        apply(recorder.resume(at: .now))
    }

    func finish() {
        apply(recorder.finish(at: .now))
        stopUpdates()
    }

    /// 記録を保存または破棄したあと、待機状態に戻す。
    func reset() {
        stopUpdates()
        recorder = RunRecorder()
        finishedSession = nil
        isSessionPresented = false
        updateAudioRouting()
    }

    /// 設定画面の「音声案内をテスト」。距離と時間の読み上げの例を流す。
    func testAnnouncement() {
        announcer.speak(SpeechText.sample)
    }

    func announceStatus() {
        announcer.speak(SpeechText.status(recorder.snapshot(at: .now)))
    }

    /// アプリが前面・背面に移ったときに呼ぶ。
    func scenePhaseChanged(_ phase: ScenePhase) {
        isInForeground = phase != .background
        updateAudioRouting()
    }

    // MARK: イヤホン操作

    private func handle(_ command: RemoteCommand) {
        // 1回押しは、状態に応じて開始・一時停止・再開を切り替える
        switch (command, recorder.state) {
        case (.primary, .idle):
            start()
        case (.primary, .running), (.primary, .autoResting):
            pause()
        case (.primary, .paused):
            resume()
        case (.nextTrack, .running), (.nextTrack, .autoResting), (.nextTrack, .paused):
            announceStatus()
        case (.nextTrack, .idle):
            announcer.speak(SpeechText.startHint)
        case (.previousTrack, .paused):
            finish()
        case (.previousTrack, .running), (.previousTrack, .autoResting):
            announcer.speak(SpeechText.finishHint)
        default:
            break
        }
    }

    /// イヤホン操作を有効にするかどうかを決め、オーディオの扱いを切り替える。
    /// - アプリが前面にある間、またはラン中だけ有効にする（待機中に背面で無音を流し続けないため）
    /// - ほかのアプリで音楽を再生中なら、音楽を優先してイヤホン操作は取らない
    ///   （このアプリが取ると音楽が止まってしまうため）
    private func updateAudioRouting() {
        let isMeasuring = recorder.state == .running || recorder.state == .autoResting || recorder.state == .paused
        let wantsControl = earphoneControlEnabled && (isInForeground || isMeasuring)
        if !wantsControl {
            remote.deactivate()
        } else if !remote.isActive && !RemoteCommandController.isOtherAudioPlaying {
            remote.activate()
        }
        syncAudioState()
    }

    /// イヤホン操作の有効・無効に合わせて、読み上げ方と表示をそろえる。
    private func syncAudioState() {
        isEarphoneControlActive = remote.isActive
        announcer.usesExclusiveSession = remote.isActive
        updateNowPlaying()
    }

    private func updateNowPlaying() {
        let detail: String
        switch recorder.state {
        case .idle: detail = "ボタンを押してスタート"
        case .running: detail = "走行中"
        case .autoResting: detail = "レスト中"
        case .paused: detail = "一時停止中"
        case .finished: detail = "ラン終了"
        }
        remote.updateNowPlaying(
            title: "かんたんトレーニング",
            detail: detail,
            isPlaying: recorder.state == .running || recorder.state == .autoResting
        )
    }

    // MARK: イベント

    private func apply(_ events: [RunRecorder.Event]) {
        guard !events.isEmpty else { return }
        for event in events {
            announcer.speak(SpeechText.text(for: event))
            if case .finished(let session) = event {
                finishedSession = session
            }
        }
        updateNowPlaying()
    }

    // MARK: 位置情報・タイマー

    private func startLocationUpdates() {
        locationTask?.cancel()
        locationTask = Task { [weak self] in
            do {
                for try await update in CLLocationUpdate.liveUpdates(.fitness) {
                    guard let self, !Task.isCancelled else { return }
                    if update.authorizationDenied || update.authorizationDeniedGlobally {
                        self.locationStatus = .denied
                        continue
                    }
                    guard let location = update.location else { continue }
                    self.locationStatus = .authorized
                    self.receive(location)
                }
            } catch {
                print("RunTracker: 位置情報の取得が止まりました: \(error)")
            }
        }
    }

    private func receive(_ location: CLLocation) {
        let sample = LocationSample(
            timestamp: location.timestamp,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            horizontalAccuracy: location.horizontalAccuracy,
            speed: location.speed
        )
        apply(recorder.add(sample))
    }

    private func startTicking() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                self.apply(self.recorder.tick(at: .now))
            }
        }
    }

    private func stopUpdates() {
        locationTask?.cancel()
        locationTask = nil
        tickTask?.cancel()
        tickTask = nil
        backgroundSession?.invalidate()
        backgroundSession = nil
    }
}
