import Foundation
import Testing
@testable import EasyTraining

private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }

private func progress(_ seconds: TimeInterval, _ meters: Double = 0) -> GuidedSessionEngine.Progress {
    .init(elapsedSeconds: seconds, distanceMeters: meters)
}

@Suite("メニューの進行（GuidedSessionEngine）")
struct GuidedSessionEngineTests {
    let plan = PlanTemplates.interval1kmX5

    @Test("時間のステップ：残り1分・残り10秒を知らせ、時間になったら次へ")
    func timeStep() {
        var engine = GuidedSessionEngine(plan: plan)
        let steps = engine.steps
        #expect(engine.start() == [.stepStarted(steps[0], previousKind: nil)])

        #expect(engine.update(progress: progress(500), currentPace: nil, at: at(500)).isEmpty)
        #expect(engine.update(progress: progress(540), currentPace: nil, at: at(540)) == [.timeRemaining(seconds: 60)])
        #expect(engine.update(progress: progress(545), currentPace: nil, at: at(545)).isEmpty)
        #expect(engine.update(progress: progress(590), currentPace: nil, at: at(590)) == [.timeRemaining(seconds: 10)])
        #expect(engine.update(progress: progress(600), currentPace: nil, at: at(600)) == [
            .stepCompleted(index: 0),
            .stepStarted(steps[1], previousKind: .warmup),
        ])
        #expect(engine.currentIndex == 1)
    }

    @Test("距離のステップ：残り200mを知らせ、距離に達したら次へ")
    func distanceStep() {
        var engine = GuidedSessionEngine(plan: plan)
        _ = engine.start()
        _ = engine.skip()  // ウォームアップを飛ばす
        let steps = engine.steps

        #expect(engine.update(progress: progress(60, 799), currentPace: 270, at: at(60)).isEmpty)
        #expect(engine.update(progress: progress(61, 800), currentPace: 270, at: at(61)) == [.distanceRemaining(meters: 200)])
        #expect(engine.update(progress: progress(62, 900), currentPace: 270, at: at(62)).isEmpty)
        #expect(engine.update(progress: progress(70, 1000), currentPace: 270, at: at(70)) == [
            .stepCompleted(index: 1),
            .stepStarted(steps[2], previousKind: .run),
        ])
    }

    @Test("目標ペースから外れたら知らせる（走り出し20秒は除き、30秒おき）")
    func paceAlerts() {
        var engine = GuidedSessionEngine(plan: plan)
        _ = engine.start()
        _ = engine.skip()

        // 目標 4'20"〜4'40"（260〜280秒/km）に対して 4'00"（240秒/km）
        #expect(engine.update(progress: progress(10, 40), currentPace: 240, at: at(10)).isEmpty)
        #expect(engine.update(progress: progress(30, 120), currentPace: 240, at: at(30)) == [.pace(.tooFast, currentPace: 240)])
        #expect(engine.update(progress: progress(40, 160), currentPace: 240, at: at(40)).isEmpty)
        #expect(engine.update(progress: progress(61, 250), currentPace: 300, at: at(61)) == [.pace(.tooSlow, currentPace: 300)])
        // 範囲内なら知らせない
        #expect(engine.update(progress: progress(100, 400), currentPace: 270, at: at(100)).isEmpty)
    }

    @Test("レストの終わりに 3、2、1 と数える")
    func restCountdown() {
        var engine = GuidedSessionEngine(plan: plan)
        _ = engine.start()
        _ = engine.skip()
        _ = engine.skip()  // 1本目を飛ばしてレストへ
        let steps = engine.steps
        #expect(engine.currentStep?.step.kind == .rest)

        #expect(engine.update(progress: progress(80), currentPace: nil, at: at(80)) == [.timeRemaining(seconds: 10)])
        #expect(engine.update(progress: progress(87.5), currentPace: nil, at: at(87.5)) == [.countdown(3)])
        #expect(engine.update(progress: progress(88.2), currentPace: nil, at: at(88.2)) == [.countdown(2)])
        #expect(engine.update(progress: progress(89.5), currentPace: nil, at: at(89.5)) == [.countdown(1)])
        #expect(engine.update(progress: progress(90), currentPace: nil, at: at(90)) == [
            .stepCompleted(index: 2),
            .stepStarted(steps[3], previousKind: .rest),
        ])
    }

    @Test("手動のステップは skip で進み、最後で完了する")
    func manualStepAndCompletion() {
        let plan = TrainingPlan(name: "手動", items: [.step(PlanStep(kind: .run, end: .manual))])
        var engine = GuidedSessionEngine(plan: plan)
        _ = engine.start()
        #expect(engine.update(progress: progress(3600, 10_000), currentPace: nil, at: at(3600)).isEmpty)
        #expect(engine.skip() == [.stepCompleted(index: 0), .planCompleted])
        #expect(engine.isFinished)
        #expect(engine.currentStep == nil)
        #expect(engine.skip().isEmpty)
    }

    @Test("画面表示用の状態")
    func status() {
        var engine = GuidedSessionEngine(plan: plan)
        _ = engine.start()
        _ = engine.skip()
        let status = engine.status(progress: progress(120, 250))
        #expect(status?.position == 2)
        #expect(status?.total == 12)
        #expect(status?.remainingMeters == 750)
        #expect(status?.fraction == 0.25)
        #expect(status?.next?.step.kind == .rest)
    }
}

@Suite("メニューランの記録")
struct GuidedRecordingTests {
    private func sample(_ seconds: TimeInterval, north meters: Double, speed: Double) -> LocationSample {
        let metersPerDegree = 6_371_000.0 * .pi / 180
        return LocationSample(
            timestamp: at(seconds),
            latitude: 35 + meters / metersPerDegree,
            longitude: 139,
            horizontalAccuracy: 5,
            speed: speed
        )
    }

    private func context(_ index: Int, _ type: SegmentType, _ title: String) -> RunRecorder.SegmentContext {
        .init(type: type, origin: .planned, stepIndex: index, stepTitle: title, plannedEnd: .manual)
    }

    @Test("ステップごとに区間を分け、止まっていた時間はステップに含めない")
    func stepsAndAutoPause() {
        var recorder = RunRecorder(settings: .init(distanceAnnouncementMeters: 0, timeAnnouncementSeconds: 0))
        _ = recorder.start(at: at(0), context: context(0, .run, "ウォームアップ"))
        for second in 0...10 {
            _ = recorder.add(sample(TimeInterval(second), north: Double(second) * 3, speed: 3))
        }

        // 予定のレスト：立ち止まっても自動の一時停止にしない
        recorder.restDetectionEnabled = false
        recorder.switchStep(to: context(1, .rest, "レスト"), at: at(10))
        var events: [RunRecorder.Event] = []
        for second in 11...30 {
            events += recorder.add(sample(TimeInterval(second), north: 30, speed: 0))
        }
        #expect(!events.contains(.restStarted))
        #expect(recorder.progress(ofStep: 1, at: at(30)).seconds == 20)
        #expect(abs(recorder.progress(ofStep: 0, at: at(30)).meters - 30) < 0.5)

        // 走るステップ：途中で止まったら自動で一時停止し、その時間はステップに含めない
        recorder.restDetectionEnabled = true
        recorder.switchStep(to: context(2, .run, "1本目"), at: at(30))
        for second in 31...40 {
            _ = recorder.add(sample(TimeInterval(second), north: 30 + Double(second - 30) * 3, speed: 3))
        }
        for second in 41...60 {
            events += recorder.add(sample(TimeInterval(second), north: 60, speed: 0))
        }
        #expect(events.contains(.restStarted))
        #expect(recorder.state == .autoResting)
        let step2 = recorder.progress(ofStep: 2, at: at(60))
        #expect(step2.seconds == 11)
        #expect(abs(step2.meters - 30) < 0.5)

        guard case .finished(let session) = recorder.finish(at: at(60)).first else {
            Issue.record("終了イベントがありません")
            return
        }
        let results = session.stepResults
        #expect(results.map(\.title) == ["ウォームアップ", "レスト", "1本目"])
        #expect(results.map(\.duration) == [10, 20, 11])
        #expect(results[1].type == .rest)
    }

    @Test("最後が予定のレストでも記録に残す")
    func keepsPlannedRestAtEnd() {
        var recorder = RunRecorder()
        _ = recorder.start(at: at(0), context: context(0, .run, "走る"))
        recorder.switchStep(to: context(1, .rest, "レスト"), at: at(60))
        guard case .finished(let session) = recorder.finish(at: at(120)).first else {
            Issue.record("終了イベントがありません")
            return
        }
        #expect(session.endedAt == at(120))
        #expect(session.stepResults.map(\.stepIndex) == [0, 1])
    }
}

@Suite("メニューランの音声案内")
struct GuidedSpeechTests {
    let steps = PlanTemplates.interval1kmX5.flattenedSteps()

    @Test func stepAnnouncements() {
        #expect(SpeechText.text(for: .stepStarted(steps[0], previousKind: nil)) == "ウォームアップ、10分。")
        #expect(SpeechText.text(for: .stepStarted(steps[1], previousKind: .warmup))
                == "1本目、1キロ。目標ペース キロ4分20秒から4分40秒。")
        #expect(SpeechText.text(for: .stepStarted(steps[2], previousKind: .run))
                == "レスト、1分30秒。ジョグでつなぎましょう。")
        #expect(SpeechText.text(for: .stepStarted(steps[3], previousKind: .rest))
                == "スタート。2本目、1キロ。目標ペース キロ4分20秒から4分40秒。")
    }

    @Test func cues() {
        #expect(SpeechText.text(for: .distanceRemaining(meters: 200)) == "残り200メートル。")
        #expect(SpeechText.text(for: .timeRemaining(seconds: 10)) == "残り10秒。")
        #expect(SpeechText.text(for: .countdown(3)) == "3")
        #expect(SpeechText.text(for: .pace(.tooSlow, currentPace: 300)) == "ペースが遅いです。現在 キロ5分。")
        #expect(SpeechText.text(for: .stepCompleted(index: 0)) == nil)
        #expect(SpeechText.text(for: .planCompleted) == "メニュー完了です。")
    }
}
