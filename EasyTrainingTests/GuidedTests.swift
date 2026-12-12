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
        #expect(SpeechText.text(for: .behindTarget(requiredPace: 310))
                == "このままでは、目標に届きません。残りは、キロ5分10秒で走りましょう。")
        #expect(SpeechText.text(for: .behindTarget(requiredPace: nil)) == "このままでは、目標には届きません。")

        var projection = GuidedSessionEngine.Projection(targetSeconds: 2520, isBehind: false)
        projection.projectedSeconds = 2490
        #expect(SpeechText.text(for: .onTarget(.good, projection: projection, count: 1))
                == "いいペースです。予想タイムは41分30秒です。このまま行きましょう。")
        #expect(SpeechText.text(for: .onTarget(.good, projection: projection, count: 2))
                == "順調です。予想タイムは41分30秒です。このまま行きましょう。")
        #expect(SpeechText.text(for: .onTarget(.comfortable, projection: projection, count: 3))
                == "余裕があります。予想タイムは41分30秒です。")
        #expect(SpeechText.text(for: .onTarget(.recovered, projection: projection, count: 0))
                == "ペースが戻りました。この調子です。")
        #expect(SpeechText.text(for: .stepCompleted(index: 0)) == nil)
        #expect(SpeechText.text(for: .planCompleted) == "メニュー完了です。")
    }
}

@Suite("目標に届くかの見込み（ペース走）")
struct TargetProjectionTests {
    /// 8km ペース走（目標 5'00"〜5'15"/km → 目標タイム 8 × 315 = 2520 秒）
    let tempo = PlanTemplates.tempoRun.flattenedSteps()[1]

    private func engineAtTempoStep() -> GuidedSessionEngine {
        var engine = GuidedSessionEngine(plan: PlanTemplates.tempoRun)
        _ = engine.start()
        _ = engine.skip()  // ウォームアップを飛ばす
        return engine
    }

    @Test("距離のステップ：予想タイムが目標タイムを超えるか")
    func distanceProjection() {
        let behind = GuidedSessionEngine.projection(for: tempo.step, progress: progress(600, 1900), recentPace: 330)
        #expect(behind?.targetSeconds == 2520)
        #expect(behind?.projectedSeconds == 600 + 6.1 * 330)
        #expect(behind?.isBehind == true)
        #expect(abs((behind?.requiredPace ?? 0) - (2520 - 600) / 6.1) < 0.001)

        let onTrack = GuidedSessionEngine.projection(for: tempo.step, progress: progress(600, 1900), recentPace: 310)
        #expect(onTrack?.isBehind == false)
    }

    @Test("時間のステップ：予想距離が目標距離に届くか")
    func timeProjection() {
        // LSD 60分（遅いほう 7'30"/km → 目標距離 8 km）
        let lsd = PlanTemplates.lsd.flattenedSteps()[0]
        let behind = GuidedSessionEngine.projection(for: lsd.step, progress: progress(1800, 3800), recentPace: 480)
        #expect(behind?.targetMeters == 8000)
        #expect(behind?.projectedMeters == 3800 + 1800.0 / 480 * 1000)
        #expect(behind?.isBehind == true)
        #expect(abs((behind?.requiredPace ?? 0) - 1800 / 4.2) < 0.001)
    }

    @Test("走り出しの遅れでは知らせない")
    func slowStartIsNotReported() {
        var engine = engineAtTempoStep()
        // 最初の数十秒は遅い（スタートの遅れ）
        #expect(engine.update(progress: progress(10, 20), currentPace: 500, at: at(10)).isEmpty)
        #expect(engine.update(progress: progress(30, 80), currentPace: 400, at: at(30)).isEmpty)
        // そのあと目標どおりに走っていれば、平均が遅くても知らせない
        #expect(engine.update(progress: progress(90, 300), currentPace: 300, at: at(90)).isEmpty)
        #expect(engine.update(progress: progress(200, 670), currentPace: 300, at: at(200)).isEmpty)
    }

    @Test("一瞬ペースが落ちただけでは知らせない")
    func shortSlowdownIsNotReported() {
        var engine = engineAtTempoStep()
        #expect(engine.update(progress: progress(100, 330), currentPace: 340, at: at(100)).isEmpty)
        #expect(engine.update(progress: progress(110, 360), currentPace: 300, at: at(110)).isEmpty)
        #expect(engine.update(progress: progress(120, 390), currentPace: 340, at: at(120)).isEmpty)
        #expect(engine.update(progress: progress(135, 435), currentPace: 340, at: at(135)).isEmpty)
    }

    @Test("届かない見込みが20秒続いたら知らせ、そのあとは60秒おき")
    func sustainedSlowdownIsReported() {
        var engine = engineAtTempoStep()
        #expect(engine.update(progress: progress(200, 650), currentPace: 340, at: at(200)).isEmpty)
        #expect(engine.update(progress: progress(210, 680), currentPace: 340, at: at(210)).isEmpty)

        let events = engine.update(progress: progress(220, 710), currentPace: 340, at: at(220))
        guard case .behindTarget(let required)? = events.first else {
            Issue.record("知らせがありません: \(events)")
            return
        }
        #expect(abs((required ?? 0) - (2520 - 220) / 7.29) < 0.001)

        #expect(engine.update(progress: progress(240, 770), currentPace: 340, at: at(240)).isEmpty)
        #expect(engine.update(progress: progress(281, 890), currentPace: 340, at: at(281)).count == 1)
    }

    @Test("目標を満たせているときは、1km ごとに前向きな声をかける")
    func encouragementEveryKilometer() {
        var engine = engineAtTempoStep()
        #expect(engine.update(progress: progress(90, 290), currentPace: 314, at: at(90)).isEmpty)

        // 1km：目標どおり（予想 2512 秒 ≦ 目標 2520 秒、余裕というほどではない）
        let first = engine.update(progress: progress(314, 1000), currentPace: 314, at: at(314))
        guard case .onTarget(.good, let projection, 1)? = first.first else {
            Issue.record("声かけがありません: \(first)")
            return
        }
        #expect(projection.projectedSeconds == 314 + 7 * 314)

        // 次の 1km までは言わない
        #expect(engine.update(progress: progress(500, 1600), currentPace: 300, at: at(500)).isEmpty)

        // 2km：目標よりはっきり速い → 余裕があります
        let second = engine.update(progress: progress(604, 2000), currentPace: 290, at: at(604))
        guard case .onTarget(.comfortable, _, 2)? = second.first else {
            Issue.record("声かけがありません: \(second)")
            return
        }
    }

    @Test("遅れていると伝えたあとに戻ったら、戻ったことを伝える")
    func recoveredAfterBehind() {
        var engine = engineAtTempoStep()
        _ = engine.update(progress: progress(200, 650), currentPace: 340, at: at(200))
        _ = engine.update(progress: progress(220, 710), currentPace: 340, at: at(220))  // 遅れの知らせ

        // 目標どおりに戻っても、20 秒続くまでは言わない
        #expect(engine.update(progress: progress(300, 950), currentPace: 290, at: at(300)).isEmpty)
        let events = engine.update(progress: progress(320, 1020), currentPace: 290, at: at(320))
        guard case .onTarget(.recovered, _, _)? = events.first else {
            Issue.record("戻ったことの知らせがありません: \(events)")
            return
        }
        #expect(events.count == 1)  // 同じタイミングの 1km の声かけとは重ねない
    }

    @Test("短いインターバル（1km 以下）では前向きな声かけをしない")
    func noEncouragementOnShortReps() {
        var engine = GuidedSessionEngine(plan: PlanTemplates.interval400mX8)
        _ = engine.start()
        _ = engine.skip()
        // 目標どおり（予想 70 + 0.15 × 220 = 103 秒 ≦ 目標 100 秒 + 5 秒）でも、区切り（1km）に届かないので言わない
        #expect(engine.update(progress: progress(70, 250), currentPace: 220, at: at(70)).isEmpty)
    }

    @Test("ゴール直前は知らせない")
    func nearEndIsNotReported() {
        var engine = engineAtTempoStep()
        func hasTargetAlert(_ events: [GuidedSessionEngine.Event]) -> Bool {
            events.contains { if case .behindTarget = $0 { return true } else { return false } }
        }
        // 「残り200メートル」は流れるが、目標の知らせは出さない
        #expect(!hasTargetAlert(engine.update(progress: progress(2500, 7900), currentPace: 400, at: at(2500))))
        #expect(!hasTargetAlert(engine.update(progress: progress(2530, 7920), currentPace: 400, at: at(2530))))
    }
}
