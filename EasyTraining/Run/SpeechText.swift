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
