import Foundation

/// 区間の種類。
enum SegmentType: String, Codable {
    case run
    case rest
}

/// 区間がどうやって作られたか。
enum SegmentOrigin: String, Codable {
    /// フリーランの通常の走行
    case free
    /// メニューのステップどおり
    case planned
    /// 停止を自動検知して作られた（信号待ちなど）
    case autoDetected
    /// ユーザーが一時停止ボタンで作った
    case manual
}

/// ランの1区間（走行 or レスト）。予定値と実績値の両方を持つ。
struct RunSegment: Identifiable, Codable, Equatable {
    var id: UUID
    var type: SegmentType
    var origin: SegmentOrigin
    var startedAt: Date
    var endedAt: Date
    var distanceMeters: Double
    /// メニューランのとき、対応するステップの ID
    var planStepID: UUID?
    /// メニューランのとき、予定されていた終了条件（予実比較用）
    var plannedEnd: StepEnd?

    init(
        id: UUID = UUID(),
        type: SegmentType,
        origin: SegmentOrigin,
        startedAt: Date,
        endedAt: Date,
        distanceMeters: Double,
        planStepID: UUID? = nil,
        plannedEnd: StepEnd? = nil
    ) {
        self.id = id
        self.type = type
        self.origin = origin
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.distanceMeters = distanceMeters
        self.planStepID = planStepID
        self.plannedEnd = plannedEnd
    }

    var duration: TimeInterval { endedAt.timeIntervalSince(startedAt) }
}

/// ルートの1点。
struct RoutePoint: Codable, Equatable {
    var latitude: Double
    var longitude: Double
    var timestamp: Date
}

/// 1回のランの記録。
struct RunSession: Identifiable, Codable, Equatable {
    var id: UUID
    var startedAt: Date
    var endedAt: Date
    /// メニューランのときのみ
    var planID: UUID?
    var planName: String?
    var segments: [RunSegment]
    var route: [RoutePoint]

    init(
        id: UUID = UUID(),
        startedAt: Date,
        endedAt: Date,
        planID: UUID? = nil,
        planName: String? = nil,
        segments: [RunSegment] = [],
        route: [RoutePoint] = []
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.planID = planID
        self.planName = planName
        self.segments = segments
        self.route = route
    }

    var isMenuRun: Bool { planID != nil }

    /// 開始から終了までの経過時間
    var elapsedTime: TimeInterval { endedAt.timeIntervalSince(startedAt) }

    /// レスト中のジョグも含めた総距離
    var totalDistanceMeters: Double { segments.reduce(0) { $0 + $1.distanceMeters } }

    /// 走行区間のみの距離
    var runDistanceMeters: Double { total(of: .run, \.distanceMeters) }

    /// 走行区間のみの時間
    var runTime: TimeInterval { total(of: .run, \.duration) }

    /// レスト区間の時間（予定・自動検知・手動の合計）
    var restTime: TimeInterval { total(of: .rest, \.duration) }

    /// 走行区間の平均ペース（秒/km）
    var averageRunPaceSecondsPerKm: Double? {
        guard runDistanceMeters > 0 else { return nil }
        return runTime / (runDistanceMeters / 1000)
    }

    private func total(of type: SegmentType, _ value: KeyPath<RunSegment, Double>) -> Double {
        segments.filter { $0.type == type }.reduce(0) { $0 + $1[keyPath: value] }
    }
}
