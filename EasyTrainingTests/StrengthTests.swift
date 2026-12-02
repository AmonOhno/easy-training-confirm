import Foundation
import Testing
@testable import EasyTraining

private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }

@Suite("筋トレのメニュー")
struct StrengthPlanTests {
    @Test("種目の表示")
    func exerciseText() {
        #expect(PlanStep.exercise("ベンチプレス", reps: 10, weightKg: 60).detailText == "60kg × 10回")
        #expect(PlanStep.exercise("スクワット", reps: 15).detailText == "自重 × 15回")
        #expect(PlanStep.exercise("プランク", seconds: 30).detailText == "自重 · 30秒")
        #expect(PlanStep.exercise("ベンチプレス", reps: 8, weightKg: 62.5).weightText == "62.5kg")
        #expect(PlanStep.exercise("", reps: 10).displayName == "種目")
    }

    @Test("時間で行う種目は時間で終わり、回数は持たない")
    func timedExercise() {
        let plank = PlanStep.exercise("プランク", reps: 10, seconds: 30)
        #expect(plank.end == .time(seconds: 30))
        #expect(plank.reps == nil)
    }

    @Test("メニューの要約は種目数とセット数")
    func summary() {
        #expect(PlanTemplates.bodyweightBeginner.summaryText == "3種目 · 9セット")
        #expect(PlanTemplates.upperBody.kind == .strength)
    }

    @Test("セットの名前と、記録に残す名前")
    func titles() {
        let steps = PlanTemplates.upperBody.flattenedSteps()
        #expect(steps[0].title == "ベンチプレス（1/3セット）")
        #expect(steps[0].recordTitle == "ベンチプレス（1/3セット） 60kg × 10回")
        #expect(steps[1].title == "レスト（1/3）")
        #expect(steps[2].title == "ベンチプレス（2/3セット）")
    }

    @Test("JSON に変換して戻せる（種類も含めて）")
    func codableRoundTrip() throws {
        let plans = PlanTemplates.strength
        let decoded = try JSONDecoder().decode([TrainingPlan].self, from: JSONEncoder().encode(plans))
        #expect(decoded == plans)
        #expect(decoded.allSatisfy { $0.kind == .strength })
    }
}

@Suite("筋トレの進行と記録")
struct StrengthSessionTests {
    @Test("回数の種目はボタンで進み、レストと時間の種目は時間で進む")
    func engineFlow() {
        var engine = GuidedSessionEngine(plan: PlanTemplates.bodyweightBeginner)
        let steps = engine.steps
        _ = engine.start()

        // スクワット（回数）は、時間がたっても自動では進まない
        #expect(engine.update(progress: .init(elapsedSeconds: 600, distanceMeters: 0), currentPace: nil, at: at(600)).isEmpty)
        #expect(engine.skip() == [.stepCompleted(index: 0), .stepStarted(steps[1], previousKind: .exercise)])

        // レスト 60秒：残り10秒、3・2・1、時間になったら次のセットへ
        #expect(engine.update(progress: .init(elapsedSeconds: 50, distanceMeters: 0), currentPace: nil, at: at(50)) == [.timeRemaining(seconds: 10)])
        #expect(engine.update(progress: .init(elapsedSeconds: 57.5, distanceMeters: 0), currentPace: nil, at: at(57.5)) == [.countdown(3)])
        #expect(engine.update(progress: .init(elapsedSeconds: 60, distanceMeters: 0), currentPace: nil, at: at(60)) == [
            .stepCompleted(index: 1),
            .stepStarted(steps[2], previousKind: .rest),
        ])

        // プランク（30秒）は時間で次へ
        while engine.currentIndex < 12 { _ = engine.skip() }
        #expect(engine.currentStep?.step.displayName == "プランク")
        #expect(engine.update(progress: .init(elapsedSeconds: 30, distanceMeters: 0), currentPace: nil, at: at(30)).first == .stepCompleted(index: 12))
    }

    @Test("セットとレストを記録し、終えたセット数を数える")
    func recording() {
        let steps = PlanTemplates.upperBody.flattenedSteps()
        func context(_ index: Int) -> RunRecorder.SegmentContext {
            .init(
                type: steps[index].step.kind == .rest ? .rest : .run,
                origin: .planned,
                stepIndex: index,
                stepTitle: steps[index].recordTitle,
                plannedEnd: steps[index].step.end
            )
        }
        var recorder = RunRecorder(settings: .init(distanceAnnouncementMeters: 0, timeAnnouncementSeconds: 0))
        recorder.restDetectionEnabled = false
        _ = recorder.start(at: at(0), context: context(0))
        recorder.switchStep(to: context(1), at: at(40))
        recorder.switchStep(to: context(2), at: at(130))
        guard case .finished(var session) = recorder.finish(at: at(170)).first else {
            Issue.record("終了イベントがありません")
            return
        }
        session.isStrength = true

        #expect(session.completedSetCount == 2)
        #expect(session.restTime == 90)
        #expect(session.totalDistanceMeters == 0)
        #expect(session.stepResults.map(\.title) == [
            "ベンチプレス（1/3セット） 60kg × 10回",
            "レスト（1/3）",
            "ベンチプレス（2/3セット） 60kg × 10回",
        ])
    }
}

@Suite("筋トレの音声案内")
struct StrengthSpeechTests {
    let upper = PlanTemplates.upperBody.flattenedSteps()
    let bodyweight = PlanTemplates.bodyweightBeginner.flattenedSteps()

    @Test func steps() {
        #expect(SpeechText.strengthStep(upper[0], next: upper[1], previousKind: nil)
                == "ベンチプレス、60キロ、10回。1セット目、3セット中。")
        #expect(SpeechText.strengthStep(upper[1], next: upper[2], previousKind: .exercise)
                == "レスト、1分30秒。次は、ベンチプレス、2セット目。")
        #expect(SpeechText.strengthStep(upper[2], next: upper[3], previousKind: .rest)
                == "スタート。ベンチプレス、60キロ、10回。2セット目、3セット中。")
        #expect(SpeechText.strengthStep(bodyweight[0], next: bodyweight[1], previousKind: nil)
                == "スクワット、15回。1セット目、3セット中。")
        #expect(SpeechText.strengthStep(bodyweight[12], next: bodyweight[13], previousKind: .rest)
                == "スタート。プランク、30秒。1セット目、3セット中。")
    }

    @Test func finished() {
        let session = RunSession(startedAt: at(0), endedAt: at(1500), isStrength: true, segments: [
            RunSegment(type: .run, origin: .planned, startedAt: at(0), endedAt: at(40), distanceMeters: 0, stepIndex: 0),
            RunSegment(type: .run, origin: .planned, startedAt: at(100), endedAt: at(140), distanceMeters: 0, stepIndex: 2),
        ])
        #expect(SpeechText.strengthFinished(session) == "トレーニングを終了しました。2セット、時間 25分。お疲れさまでした。")
    }
}

@Suite("時間のずれ")
struct TimingTests {
    @Test("時間のステップは、判定が遅れても本来の終わりの時刻で区切る")
    func completionTimeRemovesOvershoot() {
        let rest = PlanTemplates.upperBody.flattenedSteps()[1]  // レスト 90秒
        let detectedAt = at(1000.7)
        let progress = GuidedSessionEngine.Progress(elapsedSeconds: 90.7, distanceMeters: 0)
        #expect(GuidedSessionEngine.completionTime(of: rest, progress: progress, detectedAt: detectedAt) == at(1000))

        // 回数の種目（手動）は判定した時刻のまま
        let bench = PlanTemplates.upperBody.flattenedSteps()[0]
        #expect(GuidedSessionEngine.completionTime(of: bench, progress: progress, detectedAt: detectedAt) == detectedAt)
    }

    @Test("時間のステップを続けても、合計時間はメニューどおりになる")
    func noAccumulatedDrift() {
        // 1:40 → 0:40 → 1:30 → 0:40 → 1:30（合計 6:00）
        let durations: [TimeInterval] = [100, 40, 90, 40, 90]
        let plan = TrainingPlan(name: "時間", kind: .strength, items: durations.enumerated().map { index, seconds in
            .step(index.isMultiple(of: 2)
                  ? .exercise("種目\(index)", seconds: seconds)
                  : PlanStep(kind: .rest, end: .time(seconds: seconds)))
        })
        var engine = GuidedSessionEngine(plan: plan)
        var recorder = RunRecorder(settings: .init(distanceAnnouncementMeters: 0, timeAnnouncementSeconds: 0))
        recorder.restDetectionEnabled = false
        func context(_ step: ScheduledStep) -> RunRecorder.SegmentContext {
            .init(type: step.step.kind == .rest ? .rest : .run, origin: .planned, stepIndex: step.index, plannedEnd: step.step.end)
        }
        _ = recorder.start(at: at(0), context: context(engine.steps[0]))
        _ = engine.start()

        // 0.25秒ごとの見回りより少し遅れて（0.3秒おきに）判定する
        var now: TimeInterval = 0
        var finishedAt: Date?
        while finishedAt == nil, now < 1000 {
            now += 0.3
            guard let current = engine.currentStep else { break }
            let raw = recorder.progress(ofStep: current.index, at: at(now))
            let progress = GuidedSessionEngine.Progress(elapsedSeconds: raw.seconds, distanceMeters: 0)
            let events = engine.update(progress: progress, currentPace: nil, at: at(now))
            let boundary = events.contains(.stepCompleted(index: current.index))
                ? GuidedSessionEngine.completionTime(of: current, progress: progress, detectedAt: at(now))
                : at(now)
            for event in events {
                if case .stepStarted(let next, _) = event { recorder.switchStep(to: context(next), at: boundary) }
                if case .planCompleted = event { finishedAt = boundary }
            }
        }
        guard let finishedAt, case .finished(let session) = recorder.finish(at: finishedAt).first else {
            Issue.record("終了しませんでした")
            return
        }
        #expect(abs(session.elapsedTime - 360) < 0.001)
        #expect(Format.clock(session.elapsedTime) == "6:00")
        #expect(session.stepResults.map { $0.duration.rounded() } == durations)
    }
}

@Suite("アプリが止まっていたあとの追いつき")
struct CatchUpTests {
    private func context(_ step: ScheduledStep) -> RunRecorder.SegmentContext {
        .init(type: step.step.kind == .rest ? .rest : .run, origin: .planned, stepIndex: step.index, plannedEnd: step.step.end)
    }

    private func start(_ plan: TrainingPlan) -> (GuidedSessionEngine, RunRecorder) {
        var engine = GuidedSessionEngine(plan: plan)
        var recorder = RunRecorder(settings: .init(distanceAnnouncementMeters: 0, timeAnnouncementSeconds: 0))
        recorder.restDetectionEnabled = false
        _ = recorder.start(at: at(0), context: context(engine.steps[0]))
        _ = engine.start()
        return (engine, recorder)
    }

    @Test("止まっていたあいだに終わったステップを、すべて本来の時刻で区切って終了する")
    func finishesAllOverdueSteps() {
        let durations: [TimeInterval] = [100, 40, 90, 40, 90]
        let plan = TrainingPlan(name: "時間", kind: .strength, items: durations.enumerated().map { index, seconds in
            .step(index.isMultiple(of: 2)
                  ? .exercise("種目\(index)", seconds: seconds)
                  : PlanStep(kind: .rest, end: .time(seconds: seconds)))
        })
        var (engine, recorder) = start(plan)

        // 0〜500秒のあいだアプリが止まっていて、500秒の時点で戻ってきた
        let events = GuidedProgression.advance(
            engine: &engine, recorder: &recorder, to: at(500), currentPace: nil,
            context: context, detectsRest: { _ in false }
        )

        #expect(engine.isFinished)
        let completed = events.compactMap { item -> Date? in
            if case .stepCompleted = item.event { return item.time } else { return nil }
        }
        #expect(completed == [at(100), at(140), at(230), at(270), at(360)])
        #expect(events.last == .init(event: .planCompleted, time: at(360)))

        guard case .finished(let session) = recorder.finish(at: at(360)).first else {
            Issue.record("終了しませんでした")
            return
        }
        #expect(session.elapsedTime == 360)
        #expect(session.stepResults.map(\.duration) == durations)
    }

    @Test("回数の種目まで追いついたら止まり、そのあとの時間は種目の時間になる")
    func stopsAtManualStep() {
        let plan = TrainingPlan(name: "混在", kind: .strength, items: [
            .step(PlanStep(kind: .rest, end: .time(seconds: 60))),
            .step(.exercise("スクワット", reps: 15)),
            .step(PlanStep(kind: .rest, end: .time(seconds: 60))),
        ])
        var (engine, recorder) = start(plan)

        let events = GuidedProgression.advance(
            engine: &engine, recorder: &recorder, to: at(300), currentPace: nil,
            context: context, detectsRest: { _ in false }
        )

        #expect(events.map(\.time) == [at(60), at(60)])
        #expect(engine.currentIndex == 1)
        #expect(recorder.progress(ofStep: 0, at: at(300)).seconds == 60)
        #expect(recorder.progress(ofStep: 1, at: at(300)).seconds == 240)
    }

    @Test("終わっていなければ何もしない")
    func nothingOverdue() {
        var (engine, recorder) = start(PlanTemplates.upperBody)
        let events = GuidedProgression.advance(
            engine: &engine, recorder: &recorder, to: at(30), currentPace: nil,
            context: context, detectsRest: { _ in false }
        )
        #expect(events.isEmpty)
        #expect(engine.currentIndex == 0)
    }
}
