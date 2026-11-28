import Foundation
import Testing
@testable import EasyTraining

/// テスト用：基準点から北へ `meters` 進んだ位置。
private func sample(at seconds: TimeInterval, north meters: Double, speed: Double, accuracy: Double = 5) -> LocationSample {
    let metersPerDegree = 6_371_000.0 * .pi / 180
    return LocationSample(
        timestamp: Date(timeIntervalSince1970: seconds),
        latitude: 35.0 + meters / metersPerDegree,
        longitude: 139.0,
        horizontalAccuracy: accuracy,
        speed: speed
    )
}

private func date(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }

@Suite("レストの検知")
struct RestDetectorTests {
    @Test("遅い状態が続くとレスト、速い状態が続くと再開")
    func detectsRestAndResume() {
        var detector = RestDetector()
        #expect(detector.update(speed: 3, at: date(0)) == nil)
        #expect(detector.update(speed: 0.2, at: date(1)) == nil)
        #expect(detector.update(speed: 0.1, at: date(5)) == nil)
        // 1秒時点から8秒続いた
        #expect(detector.update(speed: 0, at: date(9)) == .restStarted(at: date(1)))
        #expect(detector.isResting)

        #expect(detector.update(speed: 2, at: date(20)) == nil)
        #expect(detector.update(speed: 2.5, at: date(23)) == .restEnded(at: date(20)))
        #expect(!detector.isResting)
    }

    @Test("一度走り出すまでは、遅くてもレストにならない")
    func waitsUntilMoving() {
        var detector = RestDetector()
        #expect(detector.update(speed: 0, at: date(0)) == nil)
        #expect(detector.update(speed: 0, at: date(30)) == nil)
        #expect(!detector.hasMoved)
        #expect(detector.update(speed: 3, at: date(31)) == nil)
        #expect(detector.hasMoved)
        #expect(detector.update(speed: 0, at: date(32)) == nil)
        #expect(detector.update(speed: 0, at: date(40)) == .restStarted(at: date(32)))
    }

    @Test("一瞬の減速ではレストにならない")
    func ignoresShortSlowdown() {
        var detector = RestDetector()
        #expect(detector.update(speed: 3, at: date(-1)) == nil)  // 走り出す
        #expect(detector.update(speed: 0.2, at: date(0)) == nil)
        #expect(detector.update(speed: 0.2, at: date(5)) == nil)
        #expect(detector.update(speed: 3, at: date(6)) == nil)  // ここで候補がリセットされる
        #expect(detector.update(speed: 0.2, at: date(7)) == nil)
        #expect(detector.update(speed: 0.2, at: date(12)) == nil)
        #expect(!detector.isResting)
    }
}

@Suite("ランの記録")
struct RunRecorderTests {
    @Test("開始前のキャッシュ済みの位置では、開始直後にレストにならない")
    func ignoresCachedLocationBeforeStart() {
        var recorder = RunRecorder()
        _ = recorder.start(at: date(100))
        var events: [RunRecorder.Event] = []
        // 開始の60秒前の古い位置（GPS のキャッシュ）が最初に届く
        events += recorder.add(sample(at: 40, north: 0, speed: 0))
        for second in 101...110 {
            events += recorder.add(sample(at: TimeInterval(second), north: 0, speed: 0))
            events += recorder.tick(at: date(TimeInterval(second)))
        }
        #expect(!events.contains(.restStarted))
        #expect(recorder.state == .running)
        #expect(recorder.route.allSatisfy { $0.timestamp >= date(100) })
    }

    @Test("走り出す前に立っているだけではレストにならない")
    func standingBeforeMovingIsNotRest() {
        var recorder = RunRecorder()
        _ = recorder.start(at: date(0))
        var events: [RunRecorder.Event] = []
        for second in 0...60 {
            events += recorder.add(sample(at: TimeInterval(second), north: 0, speed: 0))
            events += recorder.tick(at: date(TimeInterval(second)))
        }
        #expect(!events.contains(.restStarted))
        #expect(recorder.state == .running)
        #expect(recorder.snapshot(at: date(60)).runTime == 60)
    }

    @Test("距離と時間を記録し、1kmごとにイベントを出す")
    func recordsDistanceAndMilestones() {
        var recorder = RunRecorder(settings: .init(distanceAnnouncementMeters: 1000, timeAnnouncementSeconds: 300))
        #expect(recorder.start(at: date(0)) == [.started])

        var events: [RunRecorder.Event] = []
        // 秒速 3m で 400 秒（1200m）
        for second in 0...400 {
            events += recorder.add(sample(at: TimeInterval(second), north: Double(second) * 3, speed: 3))
            events += recorder.tick(at: date(TimeInterval(second)))
        }

        let snapshot = recorder.snapshot(at: date(400))
        #expect(abs(snapshot.distanceMeters - 1200) < 1)
        #expect(snapshot.runTime == 400)
        #expect(snapshot.restTime == 0)
        #expect(abs((snapshot.averagePace ?? 0) - 333.3) < 1)
        #expect(abs((snapshot.currentPace ?? 0) - 333.3) < 1)

        let distanceEvents = events.filter {
            if case .distanceMilestone = $0 { return true } else { return false }
        }
        #expect(distanceEvents.count == 1)
        if case .distanceMilestone(let meters, let runTime, _) = distanceEvents.first {
            #expect(meters == 1000)
            #expect(abs(runTime - 334) < 2)
        }
        // 5分（300秒）ちょうどで時間のイベント
        let timeEvents = events.compactMap { event -> TimeInterval? in
            if case .timeMilestone(let runTime, _) = event { return runTime } else { return nil }
        }
        #expect(timeEvents == [300])
    }

    @Test("止まるとレスト、走り出すと再開し、レスト時間が分かれる")
    func autoRest() {
        var recorder = RunRecorder(settings: .init(distanceAnnouncementMeters: 0, timeAnnouncementSeconds: 0))
        _ = recorder.start(at: date(0))
        var events: [RunRecorder.Event] = []

        // 0〜60秒：走る（180m）
        for second in 0...60 {
            events += recorder.add(sample(at: TimeInterval(second), north: Double(second) * 3, speed: 3))
        }
        // 61〜90秒：止まる
        for second in 61...90 {
            events += recorder.add(sample(at: TimeInterval(second), north: 180, speed: 0))
        }
        #expect(recorder.state == .autoResting)
        // 91〜120秒：また走る
        for second in 91...120 {
            events += recorder.add(sample(at: TimeInterval(second), north: 180 + Double(second - 90) * 3, speed: 3))
        }
        #expect(recorder.state == .running)

        #expect(events.contains(.restStarted))
        let restEnded = events.compactMap { event -> TimeInterval? in
            if case .restEnded(let duration) = event { return duration } else { return nil }
        }
        #expect(restEnded.count == 1)
        #expect(abs((restEnded.first ?? 0) - 30) <= 1)

        guard case .finished(let session) = recorder.finish(at: date(120)).first else {
            Issue.record("終了イベントがありません")
            return
        }
        #expect(session.segments.map(\.type) == [.run, .rest, .run])
        #expect(session.segments[1].origin == .autoDetected)
        #expect(abs(session.restTime - 30) <= 1)
        #expect(abs(session.runTime - 90) <= 1)
        #expect(abs(session.totalDistanceMeters - 270) < 1)
    }

    @Test("位置の更新が止まっても、時間の経過でレストになる")
    func staleLocationMeansRest() {
        var recorder = RunRecorder()
        _ = recorder.start(at: date(0))
        _ = recorder.add(sample(at: 0, north: 0, speed: 3))
        _ = recorder.add(sample(at: 1, north: 3, speed: 3))
        var events: [RunRecorder.Event] = []
        for second in 2...20 {
            events += recorder.tick(at: date(TimeInterval(second)))
        }
        #expect(events.contains(.restStarted))
        #expect(recorder.state == .autoResting)
    }

    @Test("一時停止中は距離も走行時間も増えず、終了前の一時停止は記録しない")
    func pauseAndFinish() {
        var recorder = RunRecorder(settings: .init(distanceAnnouncementMeters: 0, timeAnnouncementSeconds: 0))
        _ = recorder.start(at: date(0))
        for second in 0...30 {
            _ = recorder.add(sample(at: TimeInterval(second), north: Double(second) * 3, speed: 3))
        }
        #expect(recorder.pause(at: date(30)) == [.paused])
        // 一時停止中の位置は無視される
        #expect(recorder.add(sample(at: 40, north: 500, speed: 3)).isEmpty)
        #expect(recorder.snapshot(at: date(60)).runTime == 30)
        #expect(recorder.snapshot(at: date(60)).restTime == 30)

        #expect(recorder.resume(at: date(60)) == [.resumed])
        for second in 61...90 {
            _ = recorder.add(sample(at: TimeInterval(second), north: 90 + Double(second - 60) * 3, speed: 3))
        }
        _ = recorder.pause(at: date(90))

        guard case .finished(let session) = recorder.finish(at: date(200)).first else {
            Issue.record("終了イベントがありません")
            return
        }
        #expect(session.endedAt == date(90))
        #expect(session.runTime == 60)
        #expect(session.restTime == 30)
        #expect(session.segments.map(\.origin) == [.free, .manual, .free])
        #expect(recorder.state == .finished)
    }

    @Test("誤差の大きい点と、ありえない速さの移動は距離に入れない")
    func filtersBadLocations() {
        var recorder = RunRecorder()
        _ = recorder.start(at: date(0))
        _ = recorder.add(sample(at: 0, north: 0, speed: 3))
        _ = recorder.add(sample(at: 1, north: 3, speed: 3))
        _ = recorder.add(sample(at: 2, north: 50, speed: 3, accuracy: 80))   // 誤差が大きい
        _ = recorder.add(sample(at: 3, north: 200, speed: 3))                 // 2秒で約200m
        #expect(abs(recorder.snapshot(at: date(3)).distanceMeters - 3) < 0.5)
    }

    @Test("開始前・終了後の操作は無視される")
    func ignoresInvalidOperations() {
        var recorder = RunRecorder()
        #expect(recorder.pause(at: date(0)).isEmpty)
        #expect(recorder.finish(at: date(0)).isEmpty)
        _ = recorder.start(at: date(0))
        #expect(recorder.start(at: date(1)).isEmpty)
        _ = recorder.finish(at: date(2))
        #expect(recorder.resume(at: date(3)).isEmpty)
    }
}

@Suite("音声案内の文言")
struct SpeechTextTests {
    @Test func distance() {
        #expect(SpeechText.distance(350) == "350メートル")
        #expect(SpeechText.distance(2000) == "2キロ")
        #expect(SpeechText.distance(2060) == "2キロ")
        #expect(SpeechText.distance(5230) == "5.2キロ")
    }

    @Test func pace() {
        #expect(SpeechText.pace(315) == "キロ5分15秒")
        #expect(SpeechText.pace(360) == "キロ6分")
        #expect(SpeechText.pace(.nan) == "不明")
    }

    @Test func sample() {
        #expect(SpeechText.sample == "音声案内のテストです。1キロ。走行時間 5分30秒。平均ペース キロ5分30秒。")
    }

    @Test func events() {
        #expect(SpeechText.text(for: .restEnded(restDuration: 80)) == "走行を再開します。レスト1分20秒。")
        #expect(SpeechText.text(for: .distanceMilestone(distanceMeters: 3000, runTime: 930, averagePace: 310))
                == "3キロ。走行時間 15分30秒。平均ペース キロ5分10秒。")
        #expect(SpeechText.text(for: .timeMilestone(runTime: 600, distanceMeters: 2150))
                == "走行時間 10分。距離 2.1キロ。")
    }
}

@Suite("イヤホン操作の重複除去")
struct RemoteCommandDebouncerTests {
    @Test("1回押しで続けて届いた命令は1つにまとめる")
    func mergesDuplicatePresses() {
        var debouncer = RemoteCommandDebouncer(interval: 1.0)
        // 1回押し：「切り替え」と「再生」がほぼ同時に届く
        #expect(debouncer.accept(.primary, at: date(0)))
        #expect(!debouncer.accept(.primary, at: date(0.05)))
        // 次の1回押し（数秒後）は受け付ける
        #expect(debouncer.accept(.primary, at: date(5)))
        #expect(!debouncer.accept(.primary, at: date(5.3)))
    }

    @Test("種類の違う操作はまとめない")
    func keepsDifferentCommands() {
        var debouncer = RemoteCommandDebouncer(interval: 1.0)
        #expect(debouncer.accept(.primary, at: date(0)))
        #expect(debouncer.accept(.nextTrack, at: date(0.2)))
        #expect(debouncer.accept(.previousTrack, at: date(0.4)))
    }

    @Test("間隔ちょうどで次の操作を受け付ける")
    func acceptsAfterInterval() {
        var debouncer = RemoteCommandDebouncer(interval: 1.0)
        #expect(debouncer.accept(.primary, at: date(0)))
        #expect(debouncer.accept(.primary, at: date(1.0)))
    }
}
