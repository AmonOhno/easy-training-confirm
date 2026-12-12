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

    /// 目標を満たせているときの声かけの種類
    enum TargetFeedback: Equatable, Sendable {
        /// 目標どおり（いいペースです）
        case good
        /// 目標よりはっきり速い（余裕があります）
        case comfortable
        /// 遅れていると伝えたあと、目標どおりに戻った（ペースが戻りました）
        case recovered
    }

    /// 目標（ペースの範囲の遅いほう）に届くかの見込み。
    ///
    /// 走り出しの遅れや、一瞬のペースの上下では判断しない。
    /// 「今の走り方を続けたら、このステップを目標どおりに終えられるか」で判断する。
    /// - 距離のステップ：ゴールまでの予想タイムが、目標タイム（距離 × 遅いほうのペース）を超えるか
    /// - 時間のステップ：終わりまでの予想距離が、目標距離（時間 ÷ 遅いほうのペース）に届かないか
    struct Projection: Equatable, Sendable {
        /// 距離のステップの目標タイム・予想タイム（秒）
        var targetSeconds: TimeInterval?
        var projectedSeconds: TimeInterval?
        /// 時間のステップの目標距離・予想距離（m）
        var targetMeters: Double?
        var projectedMeters: Double?
        /// 残りをこのペースで走れば目標に届く（秒/km）。もう届かないときは nil
        var requiredPace: Double?
        /// 目標に届かない見込みか
        var isBehind: Bool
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
        /// このままでは目標（タイム・距離）に届かない見込み。
        /// `requiredPace` は残りに必要なペース（もう届かないときは nil）
        case behindTarget(requiredPace: Double?)
        /// 目標を満たせている（前向きな声かけ）。`count` はこのステップで何回目の声かけか（言い方を変えるため）
        case onTarget(TargetFeedback, projection: Projection, count: Int)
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
        /// 目標ペースがあるステップの、目標に届くかの見込み
        var projection: Projection?
    }

    /// 目標に届かない見込みを、続けて知らせるときの間隔（秒）
    var targetAlertInterval: TimeInterval = 60
    /// ステップ開始からこの時間・距離までは判断しない（走り出しはペースが安定しないため）
    var targetGraceSeconds: TimeInterval = 60
    var targetGraceMeters: Double = 200
    /// 届かない見込みがこの秒数続いたら知らせる（GPS の揺れで一瞬そう見えただけでは知らせない）
    var targetConfirmSeconds: TimeInterval = 20
    /// 目標を満たせているときに声をかける間隔（距離のステップは距離、時間のステップは時間）
    var encouragementMeters: Double = 1000
    var encouragementSeconds: TimeInterval = 300
    /// 「残り200メートル」を知らせる距離
    static let distanceWarning: Double = 200

    let planName: String
    let steps: [ScheduledStep]
    private(set) var currentIndex = 0
    private(set) var isFinished = false
    private var announced: Set<String> = []
    private var lastTargetAlert: Date?
    private var behindSince: Date?
    private var onTrackSince: Date?
    /// 遅れていると伝えたあと、まだ戻ったと伝えていない
    private var alertedBehind = false
    private var nextEncouragementMeters: Double = 1000
    private var nextEncouragementSeconds: TimeInterval = 300
    private var encouragementCount = 0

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

        if let feedback = targetFeedback(for: current, progress: progress, recentPace: currentPace, at: now) {
            events.append(feedback)
        }
        return events
    }

    /// 目標に届くかの見込みを計算する。目標ペースのない・手動のステップでは nil。
    /// - Parameter recentPace: 直近のペース（秒/km）。なければ、このステップの平均ペースを使う
    static func projection(for step: PlanStep, progress: Progress, recentPace: Double?) -> Projection? {
        guard step.kind != .rest, let target = step.paceTarget else { return nil }
        let averagePace = progress.distanceMeters >= 50
            ? progress.elapsedSeconds / (progress.distanceMeters / 1000)
            : nil
        let pace = recentPace ?? averagePace

        switch step.end {
        case .distance(let meters):
            let targetSeconds = meters / 1000 * target.slowestSecondsPerKm
            let remainingMeters = max(0, meters - progress.distanceMeters)
            let remainingSeconds = targetSeconds - progress.elapsedSeconds
            var projection = Projection(targetSeconds: targetSeconds, isBehind: false)
            projection.requiredPace = remainingSeconds > 0 && remainingMeters > 0
                ? remainingSeconds / (remainingMeters / 1000)
                : nil
            if let pace {
                let projected = progress.elapsedSeconds + remainingMeters / 1000 * pace
                projection.projectedSeconds = projected
                // 目標タイムの 1%（最低 5 秒）までの遅れは許す
                projection.isBehind = projected > targetSeconds + max(5, targetSeconds * 0.01)
            }
            return projection
        case .time(let seconds):
            let targetMeters = seconds / target.slowestSecondsPerKm * 1000
            let remainingSeconds = max(0, seconds - progress.elapsedSeconds)
            let remainingMeters = targetMeters - progress.distanceMeters
            var projection = Projection(targetMeters: targetMeters, isBehind: false)
            projection.requiredPace = remainingMeters > 0 && remainingSeconds > 0
                ? remainingSeconds / (remainingMeters / 1000)
                : nil
            if let pace, pace > 0 {
                let projected = progress.distanceMeters + remainingSeconds / pace * 1000
                projection.projectedMeters = projected
                // 目標距離の 1%（最低 20 m）までの不足は許す
                projection.isBehind = projected < targetMeters - max(20, targetMeters * 0.01)
            }
            return projection
        case .manual:
            return nil
        }
    }

    /// ステップが本来終わった時刻。時間のステップでは、判定した時刻から超過分をさかのぼる。
    /// 距離・手動のステップは判定した時刻のまま。
    static func completionTime(of scheduled: ScheduledStep, progress: Progress, detectedAt date: Date) -> Date {
        guard case .time(let target) = scheduled.step.end else { return date }
        let overshoot = max(0, progress.elapsedSeconds - target)
        return date.addingTimeInterval(-overshoot)
    }

    /// 画面表示用の、今のステップの状態。
    func status(progress: Progress, recentPace: Double? = nil) -> Status? {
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
        status.projection = Self.projection(for: current.step, progress: progress, recentPace: recentPace)
        return status
    }

    // MARK: 内部処理

    private mutating func advance() -> [Event] {
        let finishedKind = steps[currentIndex].step.kind
        var events: [Event] = [.stepCompleted(index: currentIndex)]
        currentIndex += 1
        announced.removeAll()
        lastTargetAlert = nil
        behindSince = nil
        onTrackSince = nil
        alertedBehind = false
        nextEncouragementMeters = encouragementMeters
        nextEncouragementSeconds = encouragementSeconds
        encouragementCount = 0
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

    /// 目標に届かない見込みが続いたときだけ知らせる。
    /// 走り出しの遅れ・一瞬のペースの上下・ゴール直前では知らせない。
    /// 目標に届くかの見込みに応じて声をかける。
    /// - 届かない見込みが続いたら知らせる（60秒おき）
    /// - 目標を満たせているときは、1km ごと（時間のステップは5分ごと）に前向きな声をかける
    /// - 遅れていると伝えたあとに戻ったら、そのことを伝える
    /// 走り出し・一瞬のペースの上下・ゴール直前では何も言わない。
    private mutating func targetFeedback(
        for current: ScheduledStep,
        progress: Progress,
        recentPace: Double?,
        at now: Date
    ) -> Event? {
        // 声かけの区切り（1km・5分）を過ぎたか。言わなかった区切りも、ここで進める
        let reachedEncouragement = passEncouragementMark(current.step, progress: progress)

        guard progress.elapsedSeconds >= targetGraceSeconds,
              progress.distanceMeters >= targetGraceMeters,
              !isNearEnd(current.step, progress: progress),
              let projection = Self.projection(for: current.step, progress: progress, recentPace: recentPace),
              projection.projectedSeconds != nil || projection.projectedMeters != nil else {
            behindSince = nil
            onTrackSince = nil
            return nil
        }

        if projection.isBehind {
            onTrackSince = nil
            let since = behindSince ?? now
            behindSince = since
            guard now.timeIntervalSince(since) >= targetConfirmSeconds else { return nil }
            if let lastTargetAlert, now.timeIntervalSince(lastTargetAlert) < targetAlertInterval {
                return nil
            }
            lastTargetAlert = now
            alertedBehind = true
            return .behindTarget(requiredPace: projection.requiredPace)
        }

        behindSince = nil
        let since = onTrackSince ?? now
        onTrackSince = since
        if alertedBehind {
            // 戻ったことは、目標どおりの状態が続いてから伝える
            guard now.timeIntervalSince(since) >= targetConfirmSeconds else { return nil }
            alertedBehind = false
            return .onTarget(.recovered, projection: projection, count: 0)
        }
        guard reachedEncouragement else { return nil }
        encouragementCount += 1
        let feedback: TargetFeedback = Self.isComfortable(projection) ? .comfortable : .good
        return .onTarget(feedback, projection: projection, count: encouragementCount)
    }

    /// 目標よりはっきり速いか（目標タイムより 3%・30 秒以上速い。時間のステップは目標距離より 3%・100 m 以上長い）
    static func isComfortable(_ projection: Projection) -> Bool {
        if let target = projection.targetSeconds, let projected = projection.projectedSeconds {
            return projected <= target - max(30, target * 0.03)
        }
        if let target = projection.targetMeters, let projected = projection.projectedMeters {
            return projected >= target + max(100, target * 0.03)
        }
        return false
    }

    /// 声かけの区切りを過ぎていたら true を返し、次の区切りに進める。
    private mutating func passEncouragementMark(_ step: PlanStep, progress: Progress) -> Bool {
        guard step.paceTarget != nil else { return false }
        var passed = false
        switch step.end {
        case .distance:
            while progress.distanceMeters >= nextEncouragementMeters {
                nextEncouragementMeters += encouragementMeters
                passed = true
            }
        case .time:
            while progress.elapsedSeconds >= nextEncouragementSeconds {
                nextEncouragementSeconds += encouragementSeconds
                passed = true
            }
        case .manual:
            break
        }
        return passed
    }

    /// ゴール直前（残り 150 m・残り 30 秒）は、言われても立て直せないので知らせない。
    private func isNearEnd(_ step: PlanStep, progress: Progress) -> Bool {
        switch step.end {
        case .distance(let meters): return meters - progress.distanceMeters < 150
        case .time(let seconds): return seconds - progress.elapsedSeconds < 30
        case .manual: return false
        }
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
