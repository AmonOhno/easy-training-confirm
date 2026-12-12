import Foundation

/// 音声案内の文言。読み上げやすい日本語に整える（例：「5.2キロ」「キロ5分15秒」）。
enum SpeechText {
    static func text(for event: RunRecorder.Event) -> String {
        switch event {
        case .started:
            return "スタート。ランを開始します。"
        case .paused:
            return "一時停止しました。"
        case .resumed:
            return "再開します。"
        case .restStarted:
            return "レストに入りました。"
        case .restEnded(let restDuration):
            return "走行を再開します。レスト\(duration(restDuration))。"
        case .distanceMilestone(let meters, let runTime, let averagePace):
            var text = "\(distance(meters))。走行時間 \(duration(runTime))。"
            if let averagePace { text += "平均ペース \(pace(averagePace))。" }
            return text
        case .timeMilestone(let runTime, let meters):
            return "走行時間 \(duration(runTime))。距離 \(distance(meters))。"
        case .finished(let session):
            var parts = ["距離 \(distance(session.totalDistanceMeters))", "走行時間 \(duration(session.runTime))"]
            if let averagePace = session.averageRunPaceSecondsPerKm {
                parts.append("平均ペース \(pace(averagePace))")
            }
            if session.restTime >= 1 {
                parts.append("レスト \(duration(session.restTime))")
            }
            return "ランを終了しました。\(parts.joined(separator: "、"))。お疲れさまでした。"
        }
    }

    // MARK: メニューラン

    /// メニューランを始めるときの案内。
    static func planStarted(_ planName: String, totalSteps: Int) -> String {
        "メニュー、\(planName)を開始します。全部で\(totalSteps)ステップです。"
    }

    static func text(for event: GuidedSessionEngine.Event) -> String? {
        switch event {
        case .stepStarted(let scheduled, let previousKind):
            var text = previousKind == .rest && scheduled.step.kind != .rest ? "スタート。" : ""
            text += stepAnnouncement(scheduled)
            return text
        case .distanceRemaining(let meters):
            return "残り\(distance(meters))。"
        case .timeRemaining(let seconds):
            return "残り\(duration(TimeInterval(seconds)))。"
        case .countdown(let count):
            return "\(count)"
        case .onTarget(let feedback, let projection, let count):
            var forecast = ""
            if let seconds = projection.projectedSeconds {
                forecast = "予想タイムは\(duration(seconds.rounded()))です。"
            } else if let meters = projection.projectedMeters {
                forecast = "予想距離は\(distance(meters))です。"
            }
            switch feedback {
            case .good:
                // 毎回同じ言い方にならないよう、順に変える
                let phrases = ["いいペースです。", "順調です。", "その調子です。"]
                return phrases[max(0, count - 1) % phrases.count] + forecast + "このまま行きましょう。"
            case .comfortable:
                return "余裕があります。" + forecast
            case .recovered:
                return "ペースが戻りました。この調子です。"
            }
        case .behindTarget(let requiredPace):
            guard let requiredPace else { return "このままでは、目標には届きません。" }
            return "このままでは、目標に届きません。残りは、\(pace(requiredPace))で走りましょう。"
        case .stepCompleted:
            return nil
        case .planCompleted:
            return "メニュー完了です。"
        }
    }

    /// ステップ開始の案内（例：「2本目、1キロ。目標ペース キロ4分20秒から4分40秒。」）
    static func stepAnnouncement(_ scheduled: ScheduledStep) -> String {
        let step = scheduled.step
        var text = scheduled.step.kind == .run && scheduled.repetition != nil
            ? "\(scheduled.title)、"
            : "\(step.kind.displayName)、"
        switch step.end {
        case .distance(let meters): text += "\(distance(meters))。"
        case .time(let seconds): text += "\(duration(seconds))。"
        case .manual: text += "終わったら、次へ進んでください。"
        }
        if let target = step.paceTarget {
            text += "目標ペース \(pace(target.fastestSecondsPerKm))から\(pace(target.slowestSecondsPerKm).replacingOccurrences(of: "キロ", with: ""))。"
        }
        if step.kind == .rest, step.restStyle == .jog {
            text += "ジョグでつなぎましょう。"
        }
        return text
    }

    // MARK: 筋トレ

    static func strengthStarted(_ planName: String) -> String {
        "筋トレ、\(planName)を開始します。セットが終わったら、ボタンで次へ進んでください。"
    }

    /// 筋トレのステップ開始の案内。
    /// 例：「ベンチプレス、60キロ、10回。1セット目、3セット中。」「レスト、1分30秒。次は、ベンチプレス、2セット目。」
    static func strengthStep(_ scheduled: ScheduledStep, next: ScheduledStep?, previousKind: StepKind?) -> String {
        let step = scheduled.step
        if step.kind == .rest {
            let seconds = stepSeconds(step)
            var text = seconds > 0 ? "レスト、\(duration(seconds))。" : "レスト。"
            if let next, next.step.kind == .exercise {
                text += "次は、\(exerciseName(next))。"
            }
            return text
        }
        var text = previousKind == .rest ? "スタート。" : ""
        text += "\(exerciseName(scheduled, includeSet: false))、\(exerciseAmount(step))。"
        if let repetition = scheduled.repetition {
            text += "\(repetition.current)セット目、\(repetition.total)セット中。"
        }
        return text
    }

    /// 筋トレの2回押しで読み上げる今の状況。
    static func strengthStatus(_ status: GuidedSessionEngine.Status) -> String {
        if status.step.step.kind == .rest {
            var text = "レスト中"
            if let remaining = status.remainingSeconds { text += "、残り\(duration(remaining.rounded(.up)))" }
            text += "。"
            if let next = status.next { text += "次は、\(exerciseName(next))、\(exerciseAmount(next.step))。" }
            return text
        }
        return "今は、\(exerciseName(status.step))、\(exerciseAmount(status.step.step))。"
    }

    static func strengthFinished(_ session: RunSession) -> String {
        "トレーニングを終了しました。\(session.completedSetCount)セット、時間 \(duration(session.elapsedTime))。お疲れさまでした。"
    }

    /// 例：「ベンチプレス、2セット目」
    private static func exerciseName(_ scheduled: ScheduledStep, includeSet: Bool = true) -> String {
        guard includeSet, let repetition = scheduled.repetition else { return scheduled.step.displayName }
        return "\(scheduled.step.displayName)、\(repetition.current)セット目"
    }

    /// 例：「60キロ、10回」「15回」「30秒」
    private static func exerciseAmount(_ step: PlanStep) -> String {
        var parts: [String] = []
        if let weight = step.weightKg, weight > 0 {
            parts.append(weight == weight.rounded() ? "\(Int(weight))キロ" : String(format: "%.1fキロ", weight))
        }
        switch step.end {
        case .time(let seconds): parts.append(duration(seconds))
        default: parts.append("\(step.reps ?? 0)回")
        }
        return parts.joined(separator: "、")
    }

    private static func stepSeconds(_ step: PlanStep) -> TimeInterval {
        if case .time(let seconds) = step.end { return seconds }
        return 0
    }

    /// メニューラン中に止まったことを検知したとき（ステップの時間は止める）。
    static let guidedAutoPaused = "止まっているため、一時停止します。"
    static let guidedAutoResumed = "再開します。"

    /// イヤホンのボタン2回押しで読み上げる現在の状況。
    static func status(_ snapshot: RunRecorder.Snapshot) -> String {
        var parts = ["距離 \(distance(snapshot.distanceMeters))", "走行時間 \(duration(snapshot.runTime))"]
        if let averagePace = snapshot.averagePace {
            parts.append("平均ペース \(pace(averagePace))")
        }
        var text = "現在、\(parts.joined(separator: "、"))。"
        switch snapshot.state {
        case .autoResting: text += "レスト中です。"
        case .paused: text += "一時停止中です。"
        default: break
        }
        return text
    }

    /// 「音声案内をテスト」で流す例文。
    static let sample = "音声案内のテストです。" + text(for: .distanceMilestone(distanceMeters: 1000, runTime: 330, averagePace: 330))

    static let startHint = "ボタンを1回押すと、ランを開始します。"
    static let finishHint = "終了するには、一時停止してからボタンを3回押してください。"

    // MARK: 読み上げ用の書式

    /// 例：350メートル、2キロ、5.2キロ（小数第1位で切り捨て）
    static func distance(_ meters: Double) -> String {
        let meters = max(0, meters)
        if meters < 1000 {
            return "\(Int(meters))メートル"
        }
        let tenths = Int(meters / 100)
        if tenths % 10 == 0 {
            return "\(tenths / 10)キロ"
        }
        return "\(tenths / 10).\(tenths % 10)キロ"
    }

    /// 例：45秒、10分30秒、1時間2分
    static func duration(_ seconds: TimeInterval) -> String {
        Format.compactDuration(seconds)
    }

    /// 例：キロ5分15秒、キロ6分
    static func pace(_ secondsPerKm: Double) -> String {
        guard secondsPerKm.isFinite, secondsPerKm > 0 else { return "不明" }
        let total = Int(secondsPerKm.rounded())
        let minutes = total / 60
        let seconds = total % 60
        return seconds == 0 ? "キロ\(minutes)分" : "キロ\(minutes)分\(seconds)秒"
    }
}
