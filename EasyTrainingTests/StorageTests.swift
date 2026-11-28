import Foundation
import SwiftData
import Testing
@testable import EasyTraining

@Suite("保存（SwiftData）")
@MainActor
struct StorageTests {
    private let container: ModelContainer

    init() throws {
        container = try ModelContainer(
            for: StoredPlan.self, StoredRunSession.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    @Test("メニューを保存して読み戻せる")
    func planRoundTrip() throws {
        let context = container.mainContext
        let plan = PlanTemplates.interval1kmX5
        context.insert(StoredPlan(plan: plan, sortOrder: 0))
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<StoredPlan>())
        #expect(fetched.count == 1)
        #expect(fetched.first?.plan.name == plan.name)
        #expect(fetched.first?.plan.items == plan.items)
    }

    @Test("メニューを更新できる")
    func planUpdate() throws {
        let context = container.mainContext
        var plan = PlanTemplates.tempoRun
        let stored = StoredPlan(plan: plan, sortOrder: 0)
        context.insert(stored)

        plan.name = "10km ペース走"
        plan.items.removeLast()
        stored.update(from: plan)

        #expect(stored.plan.name == "10km ペース走")
        #expect(stored.plan.items == plan.items)
    }

    @Test("ラン記録を保存して読み戻せる")
    func sessionRoundTrip() throws {
        let context = container.mainContext
        let start = Date(timeIntervalSince1970: 1_000)
        let session = RunSession(
            startedAt: start,
            endedAt: start.addingTimeInterval(400),
            planName: "テスト",
            segments: [
                RunSegment(type: .run, origin: .planned, startedAt: start,
                           endedAt: start.addingTimeInterval(300), distanceMeters: 1000,
                           plannedEnd: .distance(meters: 1000)),
                RunSegment(type: .rest, origin: .autoDetected, startedAt: start.addingTimeInterval(300),
                           endedAt: start.addingTimeInterval(400), distanceMeters: 0),
            ],
            route: [RoutePoint(latitude: 35.68, longitude: 139.76, timestamp: start)]
        )
        context.insert(StoredRunSession(session: session))
        try context.save()

        let fetched = try #require(try context.fetch(FetchDescriptor<StoredRunSession>()).first)
        #expect(fetched.totalDistanceMeters == 1000)
        #expect(fetched.runTime == 300)
        #expect(fetched.restTime == 100)
        #expect(fetched.session.segments == session.segments)
        #expect(fetched.session.route == session.route)
    }

    @Test("テンプレートは空のときだけ入る")
    func seedOnlyWhenEmpty() throws {
        let context = container.mainContext
        #expect(PlanSeeder.seedIfNeeded(in: context))
        #expect(try context.fetchCount(FetchDescriptor<StoredPlan>()) == PlanTemplates.all.count)

        #expect(!PlanSeeder.seedIfNeeded(in: context))
        #expect(try context.fetchCount(FetchDescriptor<StoredPlan>()) == PlanTemplates.all.count)
    }
}
