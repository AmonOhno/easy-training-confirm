import Foundation

// MARK: - メニューの種類

/// メニューの種類（ランニングか筋トレか）。
enum PlanKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case run
    case strength

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .run: return "ラン"
        case .strength: return "筋トレ"
        }
    }

    /// このメニューで使えるステップの種類
    var stepKinds: [StepKind] {
        switch self {
        case .run: return [.warmup, .run, .rest, .cooldown]
        case .strength: return [.exercise, .rest]
        }
    }
}

// MARK: - ステップの種類

/// メニューを構成する1ステップの種類。
enum StepKind: String, Codable, CaseIterable, Identifiable {
    case warmup
    case run
    case rest
    case cooldown
    /// 筋トレの種目の1セット
    case exercise

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .warmup: return "ウォームアップ"
        case .run: return "走る"
        case .rest: return "レスト"
        case .cooldown: return "クールダウン"
        case .exercise: return "種目"
        }
    }

    var symbolName: String {
        switch self {
        case .warmup: return "flame"
        case .run: return "hare"
        case .rest: return "pause.circle"
        case .cooldown: return "tortoise"
        case .exercise: return "dumbbell"
        }
    }
}

// MARK: - ステップの終了条件

/// ステップが終わる条件。
enum StepEnd: Codable, Equatable {
    /// 指定距離に達したら終了
    case distance(meters: Double)
    /// 指定時間が経過したら終了
    case time(seconds: Double)
    /// ボタン（またはイヤホン操作）で終了
    case manual

    var type: StepEndType {
        switch self {
        case .distance: return .distance
        case .time: return .time
        case .manual: return .manual
        }
    }
}

/// Picker 用の終了条件の種類。
enum StepEndType: String, CaseIterable, Identifiable {
    case distance
    case time
    case manual

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .distance: return "距離"
        case .time: return "時間"
        case .manual: return "手動"
        }
    }
}

// MARK: - 目標ペース・レストの過ごし方

/// 目標ペースの範囲（秒/km）。値が小さいほど速い。
struct PaceTarget: Codable, Equatable {
    /// これより速いと「速すぎ」
    var fastestSecondsPerKm: Double
    /// これより遅いと「遅すぎ」
    var slowestSecondsPerKm: Double

    func contains(_ secondsPerKm: Double) -> Bool {
        secondsPerKm >= fastestSecondsPerKm && secondsPerKm <= slowestSecondsPerKm
    }
}

/// レスト中の過ごし方。
enum RestStyle: String, Codable, CaseIterable, Identifiable {
    /// ジョグでつなぐ（距離も計測する）
    case jog
    /// 立ち止まって休む
    case stand

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .jog: return "ジョグ"
        case .stand: return "静止"
        }
    }
}

// MARK: - ステップ・ブロック・メニュー

struct PlanStep: Identifiable, Codable, Equatable {
    var id: UUID
    var kind: StepKind
    var end: StepEnd
    /// 走るステップの目標ペース（任意）
    var paceTarget: PaceTarget?
    /// レストステップの過ごし方（レスト以外では nil）
    var restStyle: RestStyle?
    /// 筋トレの種目名（例：ベンチプレス）
    var exerciseName: String?
    /// 筋トレの回数（回数で行う種目。時間で行う種目では nil）
    var reps: Int?
    /// 筋トレの重量（kg）。nil または 0 は自重
    var weightKg: Double?

    init(
        id: UUID = UUID(),
        kind: StepKind,
        end: StepEnd,
        paceTarget: PaceTarget? = nil,
        restStyle: RestStyle? = nil,
        exerciseName: String? = nil,
        reps: Int? = nil,
        weightKg: Double? = nil
    ) {
        self.id = id
        self.kind = kind
        self.end = end
        self.paceTarget = paceTarget
        self.restStyle = restStyle
        self.exerciseName = exerciseName
        self.reps = reps
        self.weightKg = weightKg
    }

    /// 筋トレの種目を作る。回数を指定すると「終わったらボタンで次へ」、時間を指定すると時間で次へ。
    static func exercise(_ name: String, reps: Int? = nil, seconds: TimeInterval? = nil, weightKg: Double? = nil) -> PlanStep {
        PlanStep(
            kind: .exercise,
            end: seconds.map { .time(seconds: $0) } ?? .manual,
            exerciseName: name,
            reps: seconds == nil ? reps : nil,
            weightKg: weightKg
        )
    }

    /// 種目の表示名（種目名が空なら「種目」）
    var displayName: String {
        if kind == .exercise, let name = exerciseName?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
            return name
        }
        return kind.displayName
    }

    /// 重量の表示（例：60kg、自重）
    var weightText: String {
        guard let weightKg, weightKg > 0 else { return "自重" }
        return weightKg == weightKg.rounded() ? "\(Int(weightKg))kg" : String(format: "%.1fkg", weightKg)
    }

    /// 一覧表示用の説明文（例：「1 km · 4'20"–4'40"/km」「60kg × 10回」）
    var detailText: String {
        if kind == .exercise {
            switch end {
            case .time(let seconds): return "\(weightText) · \(Format.compactDuration(seconds))"
            default: return "\(weightText) × \(reps ?? 0)回"
            }
        }
        var parts: [String] = []
        switch end {
        case .distance(let meters): parts.append(Format.compactDistance(meters))
        case .time(let seconds): parts.append(Format.compactDuration(seconds))
        case .manual: parts.append("手動で次へ")
        }
        if let pace = paceTarget {
            parts.append(Format.paceRange(pace))
        }
        if let style = restStyle {
            parts.append(style.displayName)
        }
        return parts.joined(separator: " · ")
    }
}

/// 繰り返しブロック（例：1km 走 + 90秒レスト を5回）。入れ子にはしない。
struct RepeatBlock: Identifiable, Codable, Equatable {
    var id: UUID
    var count: Int
    var steps: [PlanStep]

    init(id: UUID = UUID(), count: Int, steps: [PlanStep]) {
        self.id = id
        self.count = count
        self.steps = steps
    }
}

/// メニューの1要素。単独のステップか、繰り返しブロック。
enum PlanItem: Codable, Equatable, Identifiable {
    case step(PlanStep)
    case repeatBlock(RepeatBlock)

    var id: UUID {
        switch self {
        case .step(let step): return step.id
        case .repeatBlock(let block): return block.id
        }
    }
}

/// 実行時に展開された1ステップ（繰り返しの何本目かを含む）。
struct ScheduledStep: Identifiable, Equatable {
    struct Repetition: Equatable {
        var current: Int
        var total: Int
    }

    /// 展開後の通し番号（0始まり）
    var index: Int
    var step: PlanStep
    var repetition: Repetition?

    var id: Int { index }
}

/// トレーニングメニュー。
struct TrainingPlan: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var kind: PlanKind
    var items: [PlanItem]
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        kind: PlanKind = .run,
        items: [PlanItem],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.items = items
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// 繰り返しを展開した、実行順のステップ列。
    func flattenedSteps() -> [ScheduledStep] {
        var result: [ScheduledStep] = []
        for item in items {
            switch item {
            case .step(let step):
                result.append(ScheduledStep(index: result.count, step: step, repetition: nil))
            case .repeatBlock(let block):
                guard block.count > 0 else { continue }
                for current in 1...block.count {
                    for step in block.steps {
                        result.append(ScheduledStep(
                            index: result.count,
                            step: step,
                            repetition: .init(current: current, total: block.count)
                        ))
                    }
                }
            }
        }
        return result
    }

    /// 距離指定ステップの合計距離（m）。時間指定・手動のステップは含まない。
    var plannedDistanceMeters: Double {
        flattenedSteps().reduce(0) { total, scheduled in
            if case .distance(let meters) = scheduled.step.end { return total + meters }
            return total
        }
    }

    /// 時間指定ステップの合計時間（秒）。距離指定・手動のステップは含まない。
    var plannedTimeSeconds: Double {
        flattenedSteps().reduce(0) { total, scheduled in
            if case .time(let seconds) = scheduled.step.end { return total + seconds }
            return total
        }
    }

    /// 一覧表示用の要約。
    var summaryText: String {
        if kind == .strength {
            let sets = flattenedSteps().filter { $0.step.kind == .exercise }
            let exercises = Set(sets.map { $0.step.displayName }).count
            return "\(exercises)種目 · \(sets.count)セット"
        }
        var parts = ["\(flattenedSteps().count)ステップ"]
        if plannedDistanceMeters > 0 { parts.append("距離 \(Format.compactDistance(plannedDistanceMeters))") }
        if plannedTimeSeconds > 0 { parts.append("時間 \(Format.compactDuration(plannedTimeSeconds))") }
        return parts.joined(separator: " · ")
    }

    // MARK: 編集用ヘルパー（ステップは ID で特定する）

    func step(id: UUID) -> PlanStep? {
        for item in items {
            switch item {
            case .step(let step) where step.id == id:
                return step
            case .repeatBlock(let block):
                if let step = block.steps.first(where: { $0.id == id }) { return step }
            default:
                continue
            }
        }
        return nil
    }

    /// 同じ ID のステップを置き換える（単独・ブロック内どちらでも）。
    mutating func updateStep(_ updated: PlanStep) {
        for index in items.indices {
            switch items[index] {
            case .step(let step) where step.id == updated.id:
                items[index] = .step(updated)
                return
            case .repeatBlock(var block):
                if let stepIndex = block.steps.firstIndex(where: { $0.id == updated.id }) {
                    block.steps[stepIndex] = updated
                    items[index] = .repeatBlock(block)
                    return
                }
            default:
                continue
            }
        }
    }

    mutating func appendStep(_ step: PlanStep, toBlock blockID: UUID) {
        guard let index = items.firstIndex(where: { $0.id == blockID }),
              case .repeatBlock(var block) = items[index] else { return }
        block.steps.append(step)
        items[index] = .repeatBlock(block)
    }

    mutating func removeStep(id stepID: UUID, fromBlock blockID: UUID) {
        guard let index = items.firstIndex(where: { $0.id == blockID }),
              case .repeatBlock(var block) = items[index] else { return }
        block.steps.removeAll { $0.id == stepID }
        items[index] = .repeatBlock(block)
    }

    mutating func setRepeatCount(_ count: Int, forBlock blockID: UUID) {
        guard let index = items.firstIndex(where: { $0.id == blockID }),
              case .repeatBlock(var block) = items[index] else { return }
        block.count = max(1, count)
        items[index] = .repeatBlock(block)
    }
}
