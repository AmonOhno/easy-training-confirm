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
    /// メニューランのとき、繰り返しを展開した通し番号（同じステップの2本目・3本目を区別する）
    var stepIndex: Int?
    /// メニューランのとき、ステップの表示名（例：「2本目 走る」）
    var stepTitle: String?

    init(
        id: UUID = UUID(),
        type: SegmentType,
        origin: SegmentOrigin,
        startedAt: Date,
        endedAt: Date,
        distanceMeters: Double,
        planStepID: UUID? = nil,
        plannedEnd: StepEnd? = nil,
        stepIndex: Int? = nil,
        stepTitle: String? = nil
    ) {
        self.id = id
        self.type = type
        self.origin = origin
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.distanceMeters = distanceMeters
        self.planStepID = planStepID
        self.plannedEnd = plannedEnd
        self.stepIndex = stepIndex
        self.stepTitle = stepTitle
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
    /// 筋トレの記録か。筋トレも同じ形で記録する（種目の1セット＝走行区間、セット間のレスト＝レスト区間、距離は 0）
    var isStrength: Bool
    var segments: [RunSegment]
    var route: [RoutePoint]

    init(
        id: UUID = UUID(),
        startedAt: Date,
        endedAt: Date,
        planID: UUID? = nil,
        planName: String? = nil,
        isStrength: Bool = false,
        segments: [RunSegment] = [],
        route: [RoutePoint] = []
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.planID = planID
        self.planName = planName
        self.isStrength = isStrength
        self.segments = segments
        self.route = route
    }

    var isMenuRun: Bool { planID != nil }

    /// 筋トレで終えたセット数（予定どおり行った種目のステップの数）
    var completedSetCount: Int {
        Set(segments.filter { $0.origin == .planned && $0.type == .run }.compactMap(\.stepIndex)).count
    }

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

/// メニューランの1ステップ分の実績（予定との比較用）。
struct StepResult: Identifiable, Equatable, Sendable {
    var stepIndex: Int
    var title: String
    var type: SegmentType
    var plannedEnd: StepEnd?
    var duration: TimeInterval
    var distanceMeters: Double

    var id: Int { stepIndex }

    /// 平均ペース（秒/km）。走るステップで距離があるときだけ
    var pace: Double? {
        guard type == .run, distanceMeters >= 10 else { return nil }
        return duration / (distanceMeters / 1000)
    }
}

extension RunSession {
    /// メニューランのステップごとの実績。止まっていた時間（自動・手動の一時停止）は含めない。
    var stepResults: [StepResult] {
        var results: [Int: StepResult] = [:]
        for segment in segments where segment.origin == .planned {
            guard let index = segment.stepIndex else { continue }
            if var result = results[index] {
                result.duration += segment.duration
                result.distanceMeters += segment.distanceMeters
                results[index] = result
            } else {
                results[index] = StepResult(
                    stepIndex: index,
                    title: segment.stepTitle ?? "ステップ\(index + 1)",
                    type: segment.type,
                    plannedEnd: segment.plannedEnd,
                    duration: segment.duration,
                    distanceMeters: segment.distanceMeters
                )
            }
        }
        return results.values.sorted { $0.stepIndex < $1.stepIndex }
    }
}
