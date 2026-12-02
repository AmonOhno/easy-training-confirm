import Foundation

/// メニューの進行（`GuidedSessionEngine`）と記録（`RunRecorder`）を、ある時刻まで進める。
///
/// アプリが一時停止されていた（ほかのアプリを開いていた等）あいだに、時間のステップが
/// 1つ以上終わっていた場合でも、終わっていたステップをすべて**本来の終わりの時刻**で区切って追いつく。
/// これにより、止まっていた時間が前のステップに足されることはない。
enum GuidedProgression {
    /// 起きたイベントと、その本来の時刻
    struct TimedEvent: Equatable, Sendable {
        var event: GuidedSessionEngine.Event
        var time: Date
    }

    /// - Parameters:
    ///   - date: 今の時刻
    ///   - context: ステップの区間を作るときの情報
    ///   - detectsRest: そのステップで、止まったことを自動検知するか
    /// - Returns: 起きたイベント（時刻の古い順）
    static func advance(
        engine: inout GuidedSessionEngine,
        recorder: inout RunRecorder,
        to date: Date,
        currentPace: Double?,
        context: (ScheduledStep) -> RunRecorder.SegmentContext,
        detectsRest: (ScheduledStep) -> Bool
    ) -> [TimedEvent] {
        var result: [TimedEvent] = []
        // 1回で1ステップずつ進め、終わっていたステップがなくなるまで繰り返す
        for _ in 0...engine.steps.count {
            guard recorder.state == .running, let current = engine.currentStep else { break }
            let raw = recorder.progress(ofStep: current.index, at: date)
            let progress = GuidedSessionEngine.Progress(elapsedSeconds: raw.seconds, distanceMeters: raw.meters)
            let events = engine.update(progress: progress, currentPace: currentPace, at: date)
            guard !events.isEmpty else { break }

            let completed = events.contains(.stepCompleted(index: current.index))
            let time = completed
                ? GuidedSessionEngine.completionTime(of: current, progress: progress, detectedAt: date)
                : date
            for event in events {
                if case .stepStarted(let next, _) = event {
                    recorder.restDetectionEnabled = detectsRest(next)
                    recorder.switchStep(to: context(next), at: time)
                }
                result.append(TimedEvent(event: event, time: time))
            }
            guard completed, !engine.isFinished else { break }
        }
        return result
    }
}
