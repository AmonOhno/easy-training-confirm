import XCTest
@testable import EasyTraining

final class TrainingPlanTests: XCTestCase {
    func testFlattenExpandsRepeatBlocks() {
        let plan = PlanTemplates.interval1kmX5
        let steps = plan.flattenedSteps()

        // ウォームアップ + (走る + レスト) × 5 + クールダウン
        XCTAssertEqual(steps.count, 12)
        XCTAssertEqual(steps.first?.step.kind, .warmup)
        XCTAssertEqual(steps.last?.step.kind, .cooldown)
        XCTAssertEqual(steps.map(\.index), Array(0..<12))

        XCTAssertEqual(steps[1].step.kind, .run)
        XCTAssertEqual(steps[1].repetition, .init(current: 1, total: 5))
        XCTAssertEqual(steps[10].step.kind, .rest)
        XCTAssertEqual(steps[10].repetition, .init(current: 5, total: 5))
        XCTAssertNil(steps[0].repetition)
    }

    func testPlannedTotals() {
        let plan = PlanTemplates.interval1kmX5
        XCTAssertEqual(plan.plannedDistanceMeters, 5000)
        // ウォームアップ600 + レスト90×5 + クールダウン300
        XCTAssertEqual(plan.plannedTimeSeconds, 600 + 450 + 300)
    }

    func testEmptyRepeatBlockIsSkipped() {
        let plan = TrainingPlan(name: "空", items: [.repeatBlock(RepeatBlock(count: 0, steps: [
            PlanStep(kind: .run, end: .manual),
        ]))])
        XCTAssertTrue(plan.flattenedSteps().isEmpty)
    }

    func testUpdateStepInsideBlock() {
        var plan = PlanTemplates.interval1kmX5
        guard case .repeatBlock(let block) = plan.items[1] else { return XCTFail("ブロックがありません") }
        var rest = block.steps[1]
        rest.end = .time(seconds: 120)

        plan.updateStep(rest)

        XCTAssertEqual(plan.step(id: rest.id)?.end, .time(seconds: 120))
    }

    func testBlockEditing() {
        var plan = PlanTemplates.interval1kmX5
        let blockID = plan.items[1].id
        let extra = PlanStep(kind: .run, end: .distance(meters: 200))

        plan.appendStep(extra, toBlock: blockID)
        plan.setRepeatCount(3, forBlock: blockID)
        XCTAssertEqual(plan.flattenedSteps().count, 1 + 3 * 3 + 1)

        plan.removeStep(id: extra.id, fromBlock: blockID)
        plan.setRepeatCount(0, forBlock: blockID) // 1 未満は 1 にそろえる
        XCTAssertEqual(plan.flattenedSteps().count, 1 + 2 + 1)
        XCTAssertNil(plan.step(id: extra.id))
    }

    func testPaceTargetContains() {
        let target = PaceTarget(fastestSecondsPerKm: 260, slowestSecondsPerKm: 280)
        XCTAssertTrue(target.contains(270))
        XCTAssertTrue(target.contains(260))
        XCTAssertFalse(target.contains(255))
        XCTAssertFalse(target.contains(285))
    }

    func testPlanCodableRoundTrip() throws {
        let plans = PlanTemplates.all
        let data = try JSONEncoder().encode(plans)
        let decoded = try JSONDecoder().decode([TrainingPlan].self, from: data)
        XCTAssertEqual(decoded, plans)
    }
}

final class RunSessionTests: XCTestCase {
    func testTotals() {
        let start = Date(timeIntervalSince1970: 0)
        let session = RunSession(
            startedAt: start,
            endedAt: start.addingTimeInterval(700),
            segments: [
                RunSegment(type: .run, origin: .planned, startedAt: start,
                           endedAt: start.addingTimeInterval(270), distanceMeters: 1000),
                RunSegment(type: .rest, origin: .planned, startedAt: start.addingTimeInterval(270),
                           endedAt: start.addingTimeInterval(360), distanceMeters: 150),
                RunSegment(type: .run, origin: .planned, startedAt: start.addingTimeInterval(360),
                           endedAt: start.addingTimeInterval(640), distanceMeters: 1000),
                RunSegment(type: .rest, origin: .autoDetected, startedAt: start.addingTimeInterval(640),
                           endedAt: start.addingTimeInterval(700), distanceMeters: 0),
            ]
        )

        XCTAssertEqual(session.elapsedTime, 700)
        XCTAssertEqual(session.totalDistanceMeters, 2150)
        XCTAssertEqual(session.runDistanceMeters, 2000)
        XCTAssertEqual(session.runTime, 550)
        XCTAssertEqual(session.restTime, 150)
        XCTAssertEqual(session.averageRunPaceSecondsPerKm ?? 0, 275, accuracy: 0.001)
    }

    func testAveragePaceIsNilWithoutDistance() {
        let now = Date()
        XCTAssertNil(RunSession(startedAt: now, endedAt: now).averageRunPaceSecondsPerKm)
    }
}

final class FormatTests: XCTestCase {
    func testClock() {
        XCTAssertEqual(Format.clock(0), "0:00")
        XCTAssertEqual(Format.clock(245), "4:05")
        XCTAssertEqual(Format.clock(3723), "1:02:03")
    }

    func testDistance() {
        XCTAssertEqual(Format.distance(350), "350 m")
        XCTAssertEqual(Format.distance(8200), "8.20 km")
        XCTAssertEqual(Format.compactDistance(400), "400 m")
        XCTAssertEqual(Format.compactDistance(1000), "1 km")
        XCTAssertEqual(Format.compactDistance(1500), "1.5 km")
    }

    func testDuration() {
        XCTAssertEqual(Format.compactDuration(45), "45秒")
        XCTAssertEqual(Format.compactDuration(90), "1分30秒")
        XCTAssertEqual(Format.compactDuration(600), "10分")
        XCTAssertEqual(Format.compactDuration(3660), "1時間1分")
    }

    func testPace() {
        XCTAssertEqual(Format.pace(270), "4'30\"")
        XCTAssertEqual(Format.pace(.infinity), "--'--\"")
        XCTAssertEqual(
            Format.paceRange(PaceTarget(fastestSecondsPerKm: 260, slowestSecondsPerKm: 280)),
            "4'20\"–4'40\"/km"
        )
    }
}

final class TrainingStoreTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testFirstLaunchSeedsTemplates() {
        let store = TrainingStore(directory: directory)
        XCTAssertEqual(store.plans.count, PlanTemplates.all.count)
        XCTAssertTrue(store.sessions.isEmpty)
    }

    func testPersistsAcrossInstances() {
        let store = TrainingStore(directory: directory)
        let plan = TrainingPlan(name: "テスト", items: [.step(PlanStep(kind: .run, end: .manual))])
        store.upsert(plan)
        store.deletePlans(at: IndexSet(integer: 0))
        let now = Date()
        store.add(RunSession(startedAt: now, endedAt: now.addingTimeInterval(60)))

        let reloaded = TrainingStore(directory: directory)
        XCTAssertEqual(reloaded.plans.map(\.id), store.plans.map(\.id))
        XCTAssertTrue(reloaded.plans.contains { $0.id == plan.id })
        XCTAssertEqual(reloaded.sessions.count, 1)
    }

    func testCorruptedFileIsBackedUp() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("壊れたデータ".utf8).write(to: directory.appendingPathComponent("plans.json"))

        let store = TrainingStore(directory: directory)

        XCTAssertEqual(store.plans.count, PlanTemplates.all.count)
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertTrue(files.contains { $0.hasPrefix("plans.json.broken-") })
    }
}
