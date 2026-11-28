import Foundation
import Testing
@testable import EasyTraining

@Suite("メニュー")
struct TrainingPlanTests {
    @Test("繰り返しブロックが展開される")
    func flattenExpandsRepeatBlocks() {
        let steps = PlanTemplates.interval1kmX5.flattenedSteps()

        // ウォームアップ + (走る + レスト) × 5 + クールダウン
        #expect(steps.count == 12)
        #expect(steps.first?.step.kind == .warmup)
        #expect(steps.last?.step.kind == .cooldown)
        #expect(steps.map(\.index) == Array(0..<12))

        #expect(steps[1].step.kind == .run)
        #expect(steps[1].repetition == .init(current: 1, total: 5))
        #expect(steps[10].step.kind == .rest)
        #expect(steps[10].repetition == .init(current: 5, total: 5))
        #expect(steps[0].repetition == nil)
    }

    @Test("予定の合計距離・時間")
    func plannedTotals() {
        let plan = PlanTemplates.interval1kmX5
        #expect(plan.plannedDistanceMeters == 5000)
        // ウォームアップ600 + レスト90×5 + クールダウン300
        #expect(plan.plannedTimeSeconds == 600 + 450 + 300)
    }

    @Test("回数0のブロックは展開しない")
    func emptyRepeatBlockIsSkipped() {
        let plan = TrainingPlan(name: "空", items: [.repeatBlock(RepeatBlock(count: 0, steps: [
            PlanStep(kind: .run, end: .manual),
        ]))])
        #expect(plan.flattenedSteps().isEmpty)
    }

    @Test("ブロック内のステップを更新できる")
    func updateStepInsideBlock() throws {
        var plan = PlanTemplates.interval1kmX5
        guard case .repeatBlock(let block) = plan.items[1] else {
            Issue.record("ブロックがありません")
            return
        }
        var rest = block.steps[1]
        rest.end = .time(seconds: 120)

        plan.updateStep(rest)

        #expect(plan.step(id: rest.id)?.end == .time(seconds: 120))
    }

    @Test("ブロックの追加・削除・回数変更")
    func blockEditing() {
        var plan = PlanTemplates.interval1kmX5
        let blockID = plan.items[1].id
        let extra = PlanStep(kind: .run, end: .distance(meters: 200))

        plan.appendStep(extra, toBlock: blockID)
        plan.setRepeatCount(3, forBlock: blockID)
        #expect(plan.flattenedSteps().count == 1 + 3 * 3 + 1)

        plan.removeStep(id: extra.id, fromBlock: blockID)
        plan.setRepeatCount(0, forBlock: blockID) // 1 未満は 1 にそろえる
        #expect(plan.flattenedSteps().count == 1 + 2 + 1)
        #expect(plan.step(id: extra.id) == nil)
    }

    @Test("目標ペースの範囲判定", arguments: zip(
        [270.0, 260.0, 280.0, 255.0, 285.0],
        [true, true, true, false, false]
    ))
    func paceTargetContains(pace: Double, expected: Bool) {
        let target = PaceTarget(fastestSecondsPerKm: 260, slowestSecondsPerKm: 280)
        #expect(target.contains(pace) == expected)
    }

    @Test("JSON に変換して戻せる")
    func codableRoundTrip() throws {
        let plans = PlanTemplates.all
        let data = try JSONEncoder().encode(plans)
        let decoded = try JSONDecoder().decode([TrainingPlan].self, from: data)
        #expect(decoded == plans)
    }
}

@Suite("ラン記録")
struct RunSessionTests {
    @Test("走行・レストの集計")
    func totals() {
        let start = Date(timeIntervalSince1970: 0)
        func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

        let session = RunSession(
            startedAt: start,
            endedAt: at(700),
            segments: [
                RunSegment(type: .run, origin: .planned, startedAt: at(0), endedAt: at(270), distanceMeters: 1000),
                RunSegment(type: .rest, origin: .planned, startedAt: at(270), endedAt: at(360), distanceMeters: 150),
                RunSegment(type: .run, origin: .planned, startedAt: at(360), endedAt: at(640), distanceMeters: 1000),
                RunSegment(type: .rest, origin: .autoDetected, startedAt: at(640), endedAt: at(700), distanceMeters: 0),
            ]
        )

        #expect(session.elapsedTime == 700)
        #expect(session.totalDistanceMeters == 2150)
        #expect(session.runDistanceMeters == 2000)
        #expect(session.runTime == 550)
        #expect(session.restTime == 150)
        #expect(abs((session.averageRunPaceSecondsPerKm ?? 0) - 275) < 0.001)
    }

    @Test("距離0なら平均ペースは nil")
    func averagePaceIsNilWithoutDistance() {
        let now = Date()
        #expect(RunSession(startedAt: now, endedAt: now).averageRunPaceSecondsPerKm == nil)
    }
}

@Suite("表示の書式")
struct FormatTests {
    @Test func clock() {
        #expect(Format.clock(0) == "0:00")
        #expect(Format.clock(245) == "4:05")
        #expect(Format.clock(3723) == "1:02:03")
    }

    @Test func distance() {
        #expect(Format.distance(350) == "350 m")
        #expect(Format.distance(8200) == "8.20 km")
        #expect(Format.compactDistance(400) == "400 m")
        #expect(Format.compactDistance(1000) == "1 km")
        #expect(Format.compactDistance(1500) == "1.5 km")
    }

    @Test func duration() {
        #expect(Format.compactDuration(45) == "45秒")
        #expect(Format.compactDuration(90) == "1分30秒")
        #expect(Format.compactDuration(600) == "10分")
        #expect(Format.compactDuration(3660) == "1時間1分")
    }

    @Test func pace() {
        #expect(Format.pace(270) == "4'30\"")
        #expect(Format.pace(.infinity) == "--'--\"")
        #expect(Format.paceRange(PaceTarget(fastestSecondsPerKm: 260, slowestSecondsPerKm: 280)) == "4'20\"–4'40\"/km")
    }
}
