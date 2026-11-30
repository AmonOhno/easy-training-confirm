import Foundation

/// フリーランの記録係。位置情報と時刻を受け取って区間（走行 / レスト）を組み立て、
/// 音声案内のきっかけになるイベントを返す。
///
/// GPS や音声には依存しない純粋なロジックなので、単体テストで動作を確かめられる。
struct RunRecorder: Sendable {
    enum State: Equatable, Sendable {
        case idle
        case running
        /// 停止を自動検知してレスト中
        case autoResting
        /// 一時停止ボタンで止めている
        case paused
        case finished
    }

    struct Settings: Equatable, Sendable {
        /// 距離の読み上げ間隔（m）。0 ならオフ
        var distanceAnnouncementMeters: Double = 1000
        /// 時間の読み上げ間隔（秒）。0 ならオフ
        var timeAnnouncementSeconds: TimeInterval = 300
    }

    enum Event: Equatable, Sendable {
        case started
        case paused
        case resumed
        case restStarted
        case restEnded(restDuration: TimeInterval)
        case distanceMilestone(distanceMeters: Double, runTime: TimeInterval, averagePace: Double?)
        case timeMilestone(runTime: TimeInterval, distanceMeters: Double)
        case finished(RunSession)
    }

    /// これから作る区間の種類（フリーランの走行、メニューのステップなど）。
    struct SegmentContext: Equatable, Sendable {
        var type: SegmentType = .run
        var origin: SegmentOrigin = .free
        var planStepID: UUID?
        var stepIndex: Int?
        var stepTitle: String?
        var plannedEnd: StepEnd?

        static let freeRun = SegmentContext()
    }

    /// 画面表示用の、ある時点の集計値。
    struct Snapshot: Equatable, Sendable {
        var state: State
        var elapsedTime: TimeInterval
        var runTime: TimeInterval
        var restTime: TimeInterval
        var distanceMeters: Double
        var averagePace: Double?
        var currentPace: Double?
        /// 今の区間（レスト中ならレスト）の経過時間
        var currentSegmentDuration: TimeInterval
    }

    /// GPS の誤差がこれより大きい点は使わない（m）
    static let maxHorizontalAccuracy: Double = 25
    /// これより速い移動は GPS の飛びとみなして距離に入れない（m/s）
    static let maxPlausibleSpeed: Double = 12
    /// 位置の更新がこの秒数来なければ止まっているとみなす
    static let staleLocationInterval: TimeInterval = 5
    /// 現在ペースを計算する時間幅（秒）
    static let currentPaceWindow: TimeInterval = 30

    var settings: Settings
    /// 止まったことを自動で検知するか（メニューのレストステップ中は止める）
    var restDetectionEnabled = true
    private(set) var state: State = .idle
    /// 走行中・再開時に作る区間の種類
    private(set) var context: SegmentContext = .freeRun
    private(set) var startedAt: Date?
    private(set) var closedSegments: [RunSegment] = []
    private(set) var currentSegment: RunSegment?
    private(set) var route: [RoutePoint] = []

    private var detector = RestDetector()
    private var lastSample: LocationSample?
    private var nextDistanceMilestone: Double = 0
    private var nextTimeMilestone: TimeInterval = 0
    private var recentDistances: [TimedDistance] = []

    private struct TimedDistance: Equatable, Sendable {
        var time: Date
        var distance: Double
    }

    init(settings: Settings = Settings()) {
        self.settings = settings
    }

    private var isMeasuring: Bool { state == .running || state == .autoResting }

    // MARK: 操作

    mutating func start(at time: Date, context: SegmentContext = .freeRun) -> [Event] {
        guard state == .idle else { return [] }
        state = .running
        startedAt = time
        self.context = context
        currentSegment = makeSegment(context, at: time)
        nextDistanceMilestone = settings.distanceAnnouncementMeters
        nextTimeMilestone = settings.timeAnnouncementSeconds
        return [.started]
    }

    mutating func pause(at time: Date) -> [Event] {
        guard isMeasuring else { return [] }
        openSegment(.init(type: .rest, origin: .manual), at: time)
        state = .paused
        resetMotionTracking()
        return [.paused]
    }

    mutating func resume(at time: Date) -> [Event] {
        guard state == .paused else { return [] }
        openSegment(context, at: time)
        state = .running
        return [.resumed]
    }

    /// メニューの次のステップに切り替える。区間を区切り、以後はそのステップの区間として記録する。
    /// 一時停止中なら、再開したときにそのステップの区間を始める。
    mutating func switchStep(to context: SegmentContext, at time: Date) {
        guard state != .idle, state != .finished else { return }
        self.context = context
        detector.reset()
        switch state {
        case .running, .autoResting:
            openSegment(context, at: time)
            state = .running
        default:
            break
        }
    }

    /// メニューのステップの進み具合。止まっていた時間（自動・手動の一時停止）は含めない。
    func progress(ofStep stepIndex: Int, at now: Date) -> (seconds: TimeInterval, meters: Double) {
        var seconds: TimeInterval = 0
        var meters: Double = 0
        for segment in segments(upTo: now) where segment.stepIndex == stepIndex && segment.origin == .planned {
            seconds += segment.duration
            meters += segment.distanceMeters
        }
        return (seconds, meters)
    }

    mutating func finish(at time: Date) -> [Event] {
        guard let startedAt, state != .idle, state != .finished else { return [] }

        var segments = closedSegments
        var endedAt = time
        if var current = currentSegment {
            if current.type == .rest && current.origin != .planned {
                // 最後の一時停止・自動検知のレストは記録に含めない（メニューの予定のレストは含める）
                endedAt = current.startedAt
            } else {
                // 終了時刻で区切る（ステップの本来の終わりにさかのぼって終了することがある）
                current.endedAt = max(current.startedAt, time)
                segments.append(current)
            }
        }
        currentSegment = nil
        closedSegments = segments
        state = .finished

        let session = RunSession(
            startedAt: startedAt,
            endedAt: max(startedAt, endedAt),
            segments: segments.filter { $0.duration > 0 || $0.distanceMeters > 0 },
            route: route
        )
        return [.finished(session)]
    }

    // MARK: 入力

    /// 位置情報を1点追加する。
    mutating func add(_ sample: LocationSample) -> [Event] {
        guard isMeasuring,
              sample.horizontalAccuracy >= 0,
              sample.horizontalAccuracy <= Self.maxHorizontalAccuracy else { return [] }
        // 開始（再開）より前の位置は使わない。
        // GPS は最初にキャッシュ済みの古い位置を返すことがあり、それを使うと
        // 「開始前から止まっていた」とみなして開始直後にレストになってしまう
        if let segmentStart = currentSegment?.startedAt, lastSample == nil, sample.timestamp < segmentStart {
            return []
        }
        if let startedAt, sample.timestamp < startedAt {
            return []
        }

        var measuredSpeed = max(sample.speed, 0)
        if let last = lastSample {
            let interval = sample.timestamp.timeIntervalSince(last.timestamp)
            guard interval > 0 else { return [] }
            let distance = last.distance(to: sample)
            let derivedSpeed = distance / interval
            if derivedSpeed <= Self.maxPlausibleSpeed {
                currentSegment?.distanceMeters += distance
            }
            if sample.speed < 0 { measuredSpeed = min(derivedSpeed, Self.maxPlausibleSpeed) }
        } else if sample.speed < 0 {
            measuredSpeed = 0
        }

        lastSample = sample
        route.append(RoutePoint(latitude: sample.latitude, longitude: sample.longitude, timestamp: sample.timestamp))
        extendCurrentSegment(to: sample.timestamp)
        recordRecentDistance(at: sample.timestamp)

        var events = detectRest(speed: measuredSpeed, at: sample.timestamp)
        events += distanceMilestones(at: sample.timestamp)
        return events
    }

    /// 1秒ごとに呼ぶ。時間の読み上げと、位置の更新が止まったときのレスト判定を行う。
    mutating func tick(at now: Date) -> [Event] {
        guard isMeasuring, let current = currentSegment else { return [] }
        extendCurrentSegment(to: now)

        var events: [Event] = []
        let lastUpdate = lastSample?.timestamp ?? current.startedAt
        if now.timeIntervalSince(lastUpdate) >= Self.staleLocationInterval {
            events += detectRest(speed: 0, at: now)
        }
        events += timeMilestones(at: now)
        return events
    }

    // MARK: 集計

    /// 現在までの区間（今の区間を `now` まで延ばしたもの）。
    func segments(upTo now: Date) -> [RunSegment] {
        var segments = closedSegments
        if var current = currentSegment {
            if isMeasuring || state == .paused {
                current.endedAt = max(current.endedAt, now)
            }
            segments.append(current)
        }
        return segments
    }

    func snapshot(at now: Date) -> Snapshot {
        let start = startedAt ?? now
        let session = RunSession(startedAt: start, endedAt: max(start, now), segments: segments(upTo: now))
        let currentDuration = currentSegment.map { max(0, now.timeIntervalSince($0.startedAt)) } ?? 0
        return Snapshot(
            state: state,
            elapsedTime: state == .idle ? 0 : session.elapsedTime,
            runTime: session.runTime,
            restTime: session.restTime,
            distanceMeters: session.totalDistanceMeters,
            averagePace: session.averageRunPaceSecondsPerKm,
            currentPace: state == .running ? currentPace : nil,
            currentSegmentDuration: currentDuration
        )
    }

    /// 直近 30 秒の移動から求めた現在ペース（秒/km）。
    private var currentPace: Double? {
        guard let first = recentDistances.first, let last = recentDistances.last else { return nil }
        let interval = last.time.timeIntervalSince(first.time)
        let distance = last.distance - first.distance
        guard interval >= 10, distance >= 5 else { return nil }
        return interval / (distance / 1000)
    }

    private var totalDistance: Double {
        closedSegments.reduce(0) { $0 + $1.distanceMeters } + (currentSegment?.distanceMeters ?? 0)
    }

    // MARK: 内部処理

    private func makeSegment(_ context: SegmentContext, at time: Date) -> RunSegment {
        RunSegment(
            type: context.type,
            origin: context.origin,
            startedAt: time,
            endedAt: time,
            distanceMeters: 0,
            planStepID: context.planStepID,
            plannedEnd: context.plannedEnd,
            stepIndex: context.stepIndex,
            stepTitle: context.stepTitle
        )
    }

    private mutating func openSegment(_ context: SegmentContext, at time: Date) {
        if var current = currentSegment {
            current.endedAt = max(current.startedAt, time)
            if current.duration > 0 || current.distanceMeters > 0 {
                closedSegments.append(current)
            }
        }
        currentSegment = makeSegment(context, at: time)
    }

    private mutating func extendCurrentSegment(to time: Date) {
        guard let current = currentSegment, time > current.endedAt else { return }
        currentSegment?.endedAt = time
    }

    private mutating func resetMotionTracking() {
        detector.reset()
        lastSample = nil
        recentDistances.removeAll()
    }

    private mutating func recordRecentDistance(at time: Date) {
        recentDistances.append(TimedDistance(time: time, distance: totalDistance))
        recentDistances.removeAll { time.timeIntervalSince($0.time) > Self.currentPaceWindow }
    }

    private mutating func detectRest(speed: Double, at time: Date) -> [Event] {
        guard restDetectionEnabled,
              let transition = detector.update(speed: speed, at: time),
              let current = currentSegment else { return [] }

        switch transition {
        case .restStarted(let since):
            openSegment(.init(type: .rest, origin: .autoDetected), at: max(since, current.startedAt))
            state = .autoResting
            recentDistances.removeAll()
            return [.restStarted]
        case .restEnded(let since):
            let boundary = max(since, current.startedAt)
            openSegment(context, at: boundary)
            state = .running
            return [.restEnded(restDuration: boundary.timeIntervalSince(current.startedAt))]
        }
    }

    private mutating func distanceMilestones(at time: Date) -> [Event] {
        let step = settings.distanceAnnouncementMeters
        guard step > 0, nextDistanceMilestone > 0 else { return [] }
        var events: [Event] = []
        let distance = totalDistance
        while distance >= nextDistanceMilestone {
            let snapshot = snapshot(at: time)
            events.append(.distanceMilestone(
                distanceMeters: nextDistanceMilestone,
                runTime: snapshot.runTime,
                averagePace: snapshot.averagePace
            ))
            nextDistanceMilestone += step
        }
        return events
    }

    private mutating func timeMilestones(at time: Date) -> [Event] {
        let step = settings.timeAnnouncementSeconds
        guard step > 0, nextTimeMilestone > 0 else { return [] }
        var events: [Event] = []
        let snapshot = snapshot(at: time)
        while snapshot.runTime >= nextTimeMilestone {
            events.append(.timeMilestone(runTime: nextTimeMilestone, distanceMeters: snapshot.distanceMeters))
            nextTimeMilestone += step
        }
        return events
    }
}
