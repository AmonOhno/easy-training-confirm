import Foundation

/// 速度から「レスト（停止）」と「走行再開」を判定する。
///
/// - 信号待ちのような一瞬の減速で誤判定しないよう、しきい値を下回った（上回った）状態が
///   一定時間続いたときだけ切り替える。切り替え時刻は「続き始めた時刻」にさかのぼる。
/// - 開始（再開）直後にスタート地点で立っている間をレストにしないよう、
///   一度走り出す（再開のしきい値を超える）までは判定しない。
struct RestDetector: Equatable, Sendable {
    enum Transition: Equatable, Sendable {
        case restStarted(at: Date)
        case restEnded(at: Date)
    }

    /// これより遅い状態が続いたらレスト（m/s）。0.8 m/s ≒ 時速 2.9 km
    var restSpeed: Double = 0.8
    /// レストと判定するまでの時間（秒）
    var restDelay: TimeInterval = 8
    /// これより速い状態が続いたら走行再開（m/s）。1.5 m/s ≒ 時速 5.4 km
    var resumeSpeed: Double = 1.5
    /// 走行再開と判定するまでの時間（秒）
    var resumeDelay: TimeInterval = 3

    private(set) var isResting = false
    /// 開始（再開）後に一度でも走り出したか
    private(set) var hasMoved = false
    private var candidateSince: Date?

    /// 速度を1つ与えて、状態が切り替わったらその内容を返す。
    mutating func update(speed: Double, at time: Date) -> Transition? {
        guard hasMoved else {
            if speed >= resumeSpeed { hasMoved = true }
            return nil
        }

        let crossing = isResting ? speed >= resumeSpeed : speed < restSpeed
        guard crossing else {
            candidateSince = nil
            return nil
        }
        let since = candidateSince ?? time
        candidateSince = since
        let delay = isResting ? resumeDelay : restDelay
        guard time.timeIntervalSince(since) >= delay else { return nil }

        isResting.toggle()
        candidateSince = nil
        return isResting ? .restStarted(at: since) : .restEnded(at: since)
    }

    /// 一時停止などで判定をやり直すときに呼ぶ。
    mutating func reset() {
        isResting = false
        hasMoved = false
        candidateSince = nil
    }
}
