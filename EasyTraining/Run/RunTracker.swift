import CoreLocation
import os
import Foundation
import SwiftUI

/// ランの計測を取りまとめる（フリーランとメニューラン）。
/// GPS（CoreLocation）・1秒ごとのタイマー・音声案内・イヤホン操作を `RunRecorder` につなぎ、
/// メニューランでは `GuidedSessionEngine` でステップを進める。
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

    /// メニューランのときのステップ進行（フリーランでは nil）
    private(set) var guide: GuidedSessionEngine?
    /// メニューランのときのメニュー
    private(set) var activePlan: TrainingPlan?

    var state: RunRecorder.State { recorder.state }
    var isMenuRun: Bool { guide != nil }
    /// 筋トレのメニューを実行中か（GPS は使わない）
    var isStrength: Bool { activePlan?.kind == .strength }

    /// メニューランの今のステップの状態（画面表示用）
    func guidedStatus(at date: Date = .now) -> GuidedSessionEngine.Status? {
        guard let guide, let current = guide.currentStep else { return nil }
        return guide.status(
            progress: stepProgress(of: current, at: date),
            recentPace: recorder.snapshot(at: date).currentPace
        )
    }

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
    @ObservationIgnored private let logger = Logger(subsystem: "EasyTraining", category: "Run")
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

    /// 開始する。`plan` を渡すとメニュー（ランまたは筋トレ）、nil ならフリーラン。
    func start(plan: TrainingPlan? = nil) {
        guard recorder.state == .idle else { return }
        finishedSession = nil
        let now = Date.now

        if let plan {
            // メニューランでは、距離・時間の定期読み上げの代わりにステップごとに案内する
            var engine = GuidedSessionEngine(plan: plan)
            recorder = RunRecorder(settings: .init(distanceAnnouncementMeters: 0, timeAnnouncementSeconds: 0))
            activePlan = plan
            guard let first = engine.currentStep else { return }
            if plan.kind == .strength {
                // 筋トレは GPS を使わず、止まったことの自動検知もしない
                recorder.restDetectionEnabled = false
                _ = recorder.start(at: now, context: Self.context(for: first))
                announcer.speak(SpeechText.strengthStarted(plan.name))
            } else {
                recorder.restDetectionEnabled = first.step.kind != .rest
                prepareLocation()
                backgroundSession = CLBackgroundActivitySession()
                _ = recorder.start(at: now, context: Self.context(for: first))
                announcer.speak(SpeechText.planStarted(plan.name, totalSteps: engine.steps.count))
            }
            let events = engine.start()
            guide = engine
            applyGuide(events, at: now)
        } else {
            guide = nil
            activePlan = nil
            recorder = RunRecorder(settings: .init(
                distanceAnnouncementMeters: distanceAnnouncementMeters,
                timeAnnouncementSeconds: timeAnnouncementSeconds
            ))
            prepareLocation()
            // 画面をロックしても計測を続ける（前面にいる間に開始する必要がある）
            backgroundSession = CLBackgroundActivitySession()
            apply(recorder.start(at: now))
        }
        isSessionPresented = true
        if isStrength {
            // 筋トレは GPS を使わないため、画面をロックすると（イヤホン操作を使っていない場合）
            // アプリが止まり、レストの案内が流れなくなる。筋トレ中は画面を自動でロックしない
            UIApplication.shared.isIdleTimerDisabled = true
        } else {
            startLocationUpdates()
        }
        startTicking()
        updateAudioRouting()
    }

    func pause() {
        apply(recorder.pause(at: .now))
    }

    func resume() {
        apply(recorder.resume(at: .now))
    }

    func finish(at date: Date = .now) {
        apply(recorder.finish(at: date))
        stopUpdates()
        updateAudioRouting()
    }

    /// メニューランで今のステップを終えて次へ進む（画面の「次へ」、イヤホンの2回押し）。
    func skipStep() {
        guard var engine = guide, recorder.state != .idle, recorder.state != .finished else { return }
        let events = engine.skip()
        guide = engine
        applyGuide(events, at: .now)
    }

    /// 記録を保存または破棄したあと、待機状態に戻す。
    func reset() {
        stopUpdates()
        recorder = RunRecorder()
        guide = nil
        activePlan = nil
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
        announcer.isAppInForeground = phase != .background
        updateAudioRouting()
        if phase == .active {
            // 止まっていたあいだに終わったステップがあれば、すぐに追いつく
            advanceGuide(at: .now)
        }
    }

    // MARK: イヤホン操作

    private func handle(_ command: RemoteCommand) {
        if isStrength, recorder.state != .idle, recorder.state != .finished {
            handleStrength(command)
            return
        }
        // 1回押しは、状態に応じて開始・一時停止・再開を切り替える
        switch (command, recorder.state) {
        case (.primary, .idle):
            start()
        case (.primary, .running), (.primary, .autoResting):
            pause()
        case (.primary, .paused):
            resume()
        case (.nextTrack, .running), (.nextTrack, .autoResting), (.nextTrack, .paused):
            // メニューランでは「次のステップへ」、フリーランでは「現在の状況を読み上げ」
            if isMenuRun { skipStep() } else { announceStatus() }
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

    /// 筋トレ中のイヤホン操作。いちばん多い「セット完了」を1回押しに割り当てる。
    /// - 1回押し：セット完了・次へ（一時停止中なら再開）
    /// - 2回押し：今の状況と次の種目を読み上げ
    /// - 3回押し：一時停止・再開
    private func handleStrength(_ command: RemoteCommand) {
        switch (command, recorder.state) {
        case (.primary, .paused), (.previousTrack, .paused):
            resume()
        case (.primary, _):
            skipStep()
        case (.nextTrack, _):
            if let status = guidedStatus() {
                announcer.speak(SpeechText.strengthStatus(status))
            }
        case (.previousTrack, _):
            pause()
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
        // 筋トレは GPS を使わないため、ほかのアプリを開くとアプリが止まり、時間の計測と案内が止まってしまう。
        // 筋トレ中は、ほかのアプリの音と混ぜて無音を流し、背面でも動き続けるようにする
        let isMeasuring = recorder.state == .running || recorder.state == .autoResting || recorder.state == .paused
        announcer.keepsAppAlive = isStrength && isMeasuring
        updateNowPlaying()
    }

    private func updateNowPlaying() {
        let detail: String
        switch recorder.state {
        case .idle: detail = "ボタンを押してスタート"
        case .running: detail = isStrength ? "筋トレ中" : "走行中"
        case .autoResting: detail = "レスト中"
        case .paused: detail = "一時停止中"
        case .finished: detail = isStrength ? "筋トレ終了" : "ラン終了"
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
            switch event {
            case .restStarted where isMenuRun:
                // メニューランでは止まった時間をステップに含めない（一時停止として扱う）
                announcer.speak(SpeechText.guidedAutoPaused)
            case .restEnded where isMenuRun:
                announcer.speak(SpeechText.guidedAutoResumed)
            case .finished(var session):
                session.planID = activePlan?.id
                session.planName = activePlan?.name
                session.isStrength = isStrength
                announcer.speak(isStrength
                    ? SpeechText.strengthFinished(session)
                    : SpeechText.text(for: .finished(session)))
                finishedSession = session
            default:
                announcer.speak(SpeechText.text(for: event))
            }
        }
        updateNowPlaying()
    }

    // MARK: メニューラン

    /// 区間を作るときの情報（どのステップの区間か）。
    private static func context(for scheduled: ScheduledStep) -> RunRecorder.SegmentContext {
        RunRecorder.SegmentContext(
            type: scheduled.step.kind == .rest ? .rest : .run,
            origin: .planned,
            planStepID: scheduled.step.id,
            stepIndex: scheduled.index,
            stepTitle: scheduled.recordTitle,
            plannedEnd: scheduled.step.end
        )
    }

    private func stepProgress(of scheduled: ScheduledStep, at date: Date) -> GuidedSessionEngine.Progress {
        let progress = recorder.progress(ofStep: scheduled.index, at: date)
        return .init(elapsedSeconds: progress.seconds, distanceMeters: progress.meters)
    }

    /// 古くなった案内は読み上げない（アプリが止まっていたあいだに終わったステップなど）
    private static let staleAnnouncementInterval: TimeInterval = 2

    /// 位置の更新・0.25秒ごと・アプリに戻ったときに呼び、ステップの終わりや残りの案内を判定する。
    ///
    /// 時間のステップが終わったときは、判定した時刻ではなく本来の終わりの時刻で区切る。
    /// アプリが止まっていたあいだに複数のステップが終わっていても、すべて本来の時刻で区切って追いつく。
    private func advanceGuide(at date: Date) {
        // 一時停止中（自動・手動）はステップの時間が止まっているので判定しない
        guard var engine = guide, recorder.state == .running else { return }
        var updatedRecorder = recorder
        let strength = isStrength
        let timed = GuidedProgression.advance(
            engine: &engine,
            recorder: &updatedRecorder,
            to: date,
            currentPace: recorder.snapshot(at: date).currentPace,
            context: Self.context(for:),
            detectsRest: { !strength && $0.step.kind != .rest }
        )
        recorder = updatedRecorder
        guide = engine
        guard !timed.isEmpty else { return }

        let currentStep = engine.currentStep
        var skippedAnnouncement = false
        var announcedCurrentStep = false
        for item in timed {
            if case .stepCompleted(let index) = item.event {
                // タイマーが遅れていないかを確かめるためのログ（本来の終わりの時刻と、判定した時刻の差）
                let lag = date.timeIntervalSince(item.time)
                logger.debug("ステップ\(index + 1)終了：本来の時刻で区切り（判定の遅れ \(lag, format: .fixed(precision: 2))秒）")
            }
            let isStale = date.timeIntervalSince(item.time) > Self.staleAnnouncementInterval
            if isStale {
                if case .stepStarted = item.event { skippedAnnouncement = true }
            } else {
                speak(item.event)
                if let currentStep, isStartEvent(item.event, of: currentStep) { announcedCurrentStep = true }
            }
            if case .planCompleted = item.event {
                finish(at: item.time)
                return
            }
        }
        // 止まっていたあいだにステップが進んでいたら、途中のステップは読み上げず、今のステップだけを案内する
        if skippedAnnouncement, !announcedCurrentStep, let currentStep {
            speak(.stepStarted(currentStep, previousKind: nil))
        }
    }

    private func isStartEvent(_ event: GuidedSessionEngine.Event, of step: ScheduledStep) -> Bool {
        if case .stepStarted(let started, _) = event { return started.index == step.index }
        return false
    }

    /// メニューのイベントを読み上げる。
    private func speak(_ event: GuidedSessionEngine.Event) {
        if isStrength, case .stepStarted(let scheduled, let previousKind) = event {
            // 筋トレでは、レストの案内で次の種目も伝える
            let steps = guide?.steps ?? []
            let next = steps.indices.contains(scheduled.index + 1) ? steps[scheduled.index + 1] : nil
            announcer.speak(
                SpeechText.strengthStep(scheduled, next: next, previousKind: previousKind),
                interrupting: true
            )
        } else if let text = SpeechText.text(for: event) {
            // ステップ開始の案内は、まだ流れていない古い案内（カウントダウンなど）を打ち切ってすぐに流す
            var interrupting = false
            if case .stepStarted = event { interrupting = true }
            announcer.speak(text, interrupting: interrupting)
        }
    }

    /// 開始・「次へ」のときのイベントを処理する（区間の切り替えと読み上げ）。
    private func applyGuide(_ events: [GuidedSessionEngine.Event], at date: Date) {
        for event in events {
            speak(event)
            switch event {
            case .stepStarted(let scheduled, _):
                // 予定のレストでは、立ち止まっていても自動の一時停止にしない（筋トレでは常に検知しない）
                recorder.restDetectionEnabled = !isStrength && scheduled.step.kind != .rest
                recorder.switchStep(to: Self.context(for: scheduled), at: date)
            case .planCompleted:
                finish(at: date)
            default:
                break
            }
        }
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
        advanceGuide(at: location.timestamp)
    }

    private func startTicking() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                // 0.25秒ごとに見回り、ステップの終わり・カウントダウンの遅れを小さくする
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { return }
                let now = Date.now
                self.apply(self.recorder.tick(at: now))
                self.advanceGuide(at: now)
            }
        }
    }

    private func stopUpdates() {
        UIApplication.shared.isIdleTimerDisabled = false
        locationTask?.cancel()
        locationTask = nil
        tickTask?.cancel()
        tickTask = nil
        backgroundSession?.invalidate()
        backgroundSession = nil
    }
}
