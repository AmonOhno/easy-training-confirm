import Foundation

/// メニューを1ステップずつ進める。
///
/// 画面・GPS・音声には依存せず、「今のステップの進み具合（時間・距離）」と「今のペース」を受け取って、
/// 次へ進むタイミングと音声案内のきっかけ（イベント）を返すだけの純粋なロジック。
/// ランニングでは距離・時間で自動的に進み、手動のステップはボタン（`skip()`）で進む。
/// 筋トレ（Step 5）でも同じ仕組みを使う想定。
struct GuidedSessionEngine: Sendable {
    /// 今のステップの進み具合（一時停止中の時間は含めない）
    struct Progress: Equatable, Sendable {
        var elapsedSeconds: TimeInterval
        var distanceMeters: Double
    }

    enum PaceFeedback: Equatable, Sendable {
        case tooFast
        case tooSlow
    }

    enum Event: Equatable, Sendable {
        /// ステップ開始。`previousKind` は直前のステップの種類（最初は nil）
        case stepStarted(ScheduledStep, previousKind: StepKind?)
        /// 距離指定のステップの残り（例：残り200メートル）
        case distanceRemaining(meters: Double)
        /// 時間指定のステップの残り（例：残り1分、残り10秒）
        case timeRemaining(seconds: Int)
        /// レストの終わりのカウントダウン（3、2、1）
        case countdown(Int)
        /// 目標ペースから外れている
        case pace(PaceFeedback, currentPace: Double)
        case stepCompleted(index: Int)
        case planCompleted
    }

    /// 今のステップの状態（画面表示用）。
    struct Status: Equatable, Sendable {
        var step: ScheduledStep
        var next: ScheduledStep?
        /// 1始まりの位置
        var position: Int
        var total: Int
        var progress: Progress
        var remainingMeters: Double?
        var remainingSeconds: TimeInterval?
        /// 0〜1。手動のステップでは nil
        var fraction: Double?
    }

    /// 目標ペースから外れたときに知らせる間隔（秒）
    var paceAlertInterval: TimeInterval = 30
    /// ステップ開始からこの秒数はペースを知らせない（走り出しはペースが安定しないため）
    var paceGracePeriod: TimeInterval = 20
    /// 「残り200メートル」を知らせる距離
    static let distanceWarning: Double = 200

    let planName: String
    let steps: [ScheduledStep]
    private(set) var currentIndex = 0
    private(set) var isFinished = false
    private var announced: Set<String> = []
    private var lastPaceAlert: Date?

    init(plan: TrainingPlan) {
        planName = plan.name
        steps = plan.flattenedSteps()
    }

    var currentStep: ScheduledStep? {
        guard !isFinished, steps.indices.contains(currentIndex) else { return nil }
        return steps[currentIndex]
    }

    var nextStep: ScheduledStep? {
        let next = currentIndex + 1
        guard !isFinished, steps.indices.contains(next) else { return nil }
        return steps[next]
    }

    // MARK: 操作

    mutating func start() -> [Event] {
        guard let first = currentStep else {
            isFinished = true
            return [.planCompleted]
        }
        return [.stepStarted(first, previousKind: nil)]
    }

    /// 今のステップを終えて次へ進む（手動のステップ、またはスキップ）。
    mutating func skip() -> [Event] {
        guard currentStep != nil else { return [] }
        return advance()
    }

    /// 進み具合を与えて、必要なら次へ進める。1秒ごとと位置の更新ごとに呼ぶ。
    mutating func update(progress: Progress, currentPace: Double?, at now: Date) -> [Event] {
        guard let current = currentStep else { return [] }
        var events: [Event] = []

        switch current.step.end {
        case .distance(let target):
            let remaining = target - progress.distanceMeters
            if remaining <= 0 { return advance() }
            if target > Self.distanceWarning * 2, remaining <= Self.distanceWarning, mark("d200") {
                events.append(.distanceRemaining(meters: Self.distanceWarning))
            }
        case .time(let target):
            let remaining = target - progress.elapsedSeconds
            if remaining <= 0 { return advance() }
            events += timeCues(target: target, remaining: remaining, kind: current.step.kind)
        case .manual:
            break
        }

        if let feedback = paceFeedback(for: current, progress: progress, currentPace: currentPace, at: now) {
            events.append(feedback)
        }
        return events
    }

    /// ステップが本来終わった時刻。時間のステップでは、判定した時刻から超過分をさかのぼる。
    /// 距離・手動のステップは判定した時刻のまま。
    static func completionTime(of scheduled: ScheduledStep, progress: Progress, detectedAt date: Date) -> Date {
        guard case .time(let target) = scheduled.step.end else { return date }
        let overshoot = max(0, progress.elapsedSeconds - target)
        return date.addingTimeInterval(-overshoot)
    }

    /// 画面表示用の、今のステップの状態。
    func status(progress: Progress) -> Status? {
        guard let current = currentStep else { return nil }
        var status = Status(
            step: current,
            next: nextStep,
            position: currentIndex + 1,
            total: steps.count,
            progress: progress
        )
        switch current.step.end {
        case .distance(let target):
            status.remainingMeters = max(0, target - progress.distanceMeters)
            status.fraction = min(1, progress.distanceMeters / target)
        case .time(let target):
            status.remainingSeconds = max(0, target - progress.elapsedSeconds)
            status.fraction = min(1, progress.elapsedSeconds / target)
        case .manual:
            break
        }
        return status
    }

    // MARK: 内部処理

    private mutating func advance() -> [Event] {
        let finishedKind = steps[currentIndex].step.kind
        var events: [Event] = [.stepCompleted(index: currentIndex)]
        currentIndex += 1
        announced.removeAll()
        lastPaceAlert = nil
        if let next = currentStep {
            events.append(.stepStarted(next, previousKind: finishedKind))
        } else {
            isFinished = true
            events.append(.planCompleted)
        }
        return events
    }

    /// まだ知らせていなければ印をつけて true を返す。
    private mutating func mark(_ key: String) -> Bool {
        announced.insert(key).inserted
    }

    private mutating func timeCues(target: TimeInterval, remaining: TimeInterval, kind: StepKind) -> [Event] {
        var events: [Event] = []
        if target >= 180, remaining <= 60, mark("t60") {
            events.append(.timeRemaining(seconds: 60))
        }
        if target >= 30, remaining <= 10, remaining > 3, mark("t10") {
            events.append(.timeRemaining(seconds: 10))
        }
        // レストの終わりは 3、2、1 と数える（次のステップへの合図）
        if kind == .rest, nextStep != nil {
            let count = Int(remaining.rounded(.up))
            if (1...3).contains(count), mark("c\(count)") {
                events.append(.countdown(count))
            }
        }
        return events
    }

    private mutating func paceFeedback(
        for current: ScheduledStep,
        progress: Progress,
        currentPace: Double?,
        at now: Date
    ) -> Event? {
        guard current.step.kind != .rest,
              let target = current.step.paceTarget,
              let pace = currentPace,
              progress.elapsedSeconds >= paceGracePeriod,
              !target.contains(pace) else { return nil }
        if let lastPaceAlert, now.timeIntervalSince(lastPaceAlert) < paceAlertInterval {
            return nil
        }
        lastPaceAlert = now
        return .pace(pace < target.fastestSecondsPerKm ? .tooFast : .tooSlow, currentPace: pace)
    }
}

extension ScheduledStep {
    /// 表示・読み上げ用の名前（例：「2本目 走る」「ウォームアップ」）
    var title: String {
        if step.kind == .exercise {
            guard let repetition else { return step.displayName }
            return "\(step.displayName)（\(repetition.current)/\(repetition.total)セット）"
        }
        if let repetition, step.kind == .run {
            return "\(repetition.current)本目"
        }
        if let repetition, step.kind == .rest {
            return "レスト（\(repetition.current)/\(repetition.total)）"
        }
        return step.kind.displayName
    }

    /// 記録に残す名前。筋トレでは重量と回数も入れる（例：「ベンチプレス（1/3セット） 60kg × 10回」）
    var recordTitle: String {
        step.kind == .exercise ? "\(title) \(step.detailText)" : title
    }
}
