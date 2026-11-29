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
