import Foundation
import SwiftData

// 保存は SwiftData を使う。
//
// メニューのステップや区間は「関連値つき enum」を含む入れ子構造で、SwiftData の
// 属性として直接持たせると扱いが不安定になりやすい。そこで、
//  - 一覧・並べ替え・集計に使う項目（名前、日時、距離など）は普通の属性
//  - 入れ子の中身（ステップ、区間、ルート）は JSON にした Data
// として保存し、画面やロジックでは値型（TrainingPlan / RunSession）に戻して使う。

/// 保存されたメニュー。
@Model
final class StoredPlan {
    @Attribute(.unique) var id: UUID
    var name: String
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date
    var itemsData: Data
    /// メニューの種類（PlanKind の rawValue）。既存のメニューはランとして扱う
    var kindRaw: String = PlanKind.run.rawValue

    var kind: PlanKind { PlanKind(rawValue: kindRaw) ?? .run }

    init(plan: TrainingPlan, sortOrder: Int) {
        id = plan.id
        name = plan.name
        kindRaw = plan.kind.rawValue
        self.sortOrder = sortOrder
        createdAt = plan.createdAt
        updatedAt = plan.updatedAt
        itemsData = Self.encode(plan.items)
    }

    /// 値型に戻したメニュー。
    var plan: TrainingPlan {
        TrainingPlan(
            id: id,
            name: name,
            kind: kind,
            items: (try? JSONDecoder().decode([PlanItem].self, from: itemsData)) ?? [],
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    func update(from plan: TrainingPlan) {
        name = plan.name
        itemsData = Self.encode(plan.items)
        updatedAt = .now
    }

    private static func encode(_ items: [PlanItem]) -> Data {
        (try? JSONEncoder().encode(items)) ?? Data()
    }
}

/// 保存されたラン記録。
@Model
final class StoredRunSession {
    @Attribute(.unique) var id: UUID
    var startedAt: Date
    var endedAt: Date
    var planID: UUID?
    var planName: String?
    /// 筋トレの記録か（既存の記録はランとして扱う）
    var isStrength: Bool = false
    // 一覧表示や集計用に、よく使う値は属性として持っておく
    var totalDistanceMeters: Double
    var runTime: Double
    var restTime: Double
    @Attribute(.externalStorage) var segmentsData: Data
    @Attribute(.externalStorage) var routeData: Data

    init(session: RunSession) {
        id = session.id
        startedAt = session.startedAt
        endedAt = session.endedAt
        planID = session.planID
        planName = session.planName
        isStrength = session.isStrength
        totalDistanceMeters = session.totalDistanceMeters
        runTime = session.runTime
        restTime = session.restTime
        segmentsData = (try? JSONEncoder().encode(session.segments)) ?? Data()
        routeData = (try? JSONEncoder().encode(session.route)) ?? Data()
    }

    /// 値型に戻したラン記録。
    var session: RunSession {
        RunSession(
            id: id,
            startedAt: startedAt,
            endedAt: endedAt,
            planID: planID,
            planName: planName,
            isStrength: isStrength,
            segments: (try? JSONDecoder().decode([RunSegment].self, from: segmentsData)) ?? [],
            route: (try? JSONDecoder().decode([RoutePoint].self, from: routeData)) ?? []
        )
    }
}

/// 初回起動時にテンプレートのメニューを入れる。
enum PlanSeeder {
    /// - Returns: テンプレートを入れたら true
    @MainActor
    @discardableResult
    static func seedIfNeeded(in context: ModelContext) -> Bool {
        let count = (try? context.fetchCount(FetchDescriptor<StoredPlan>())) ?? 0
        guard count == 0 else { return false }
        for (index, plan) in PlanTemplates.all.enumerated() {
            context.insert(StoredPlan(plan: plan, sortOrder: index))
        }
        try? context.save()
        return true
    }

    /// 筋トレのテンプレートを入れる（ランのテンプレートだけが入っている既存の利用者向け）。
    /// 筋トレのメニューが1つもないときだけ入れる。
    @MainActor
    @discardableResult
    static func seedStrengthIfNeeded(in context: ModelContext) -> Bool {
        let strength = PlanKind.strength.rawValue
        let descriptor = FetchDescriptor<StoredPlan>(predicate: #Predicate { $0.kindRaw == strength })
        let count = (try? context.fetchCount(descriptor)) ?? 0
        guard count == 0 else { return false }
        let start = ((try? context.fetch(FetchDescriptor<StoredPlan>()))?.map(\.sortOrder).max() ?? -1) + 1
        for (offset, plan) in PlanTemplates.strength.enumerated() {
            context.insert(StoredPlan(plan: plan, sortOrder: start + offset))
        }
        try? context.save()
        return true
    }
}
