import Foundation

/// 初回起動時に用意するメニューのテンプレート。
enum PlanTemplates {
    static var all: [TrainingPlan] {
        [interval1kmX5, interval400mX8, tempoRun, buildUp, lsd]
    }

    /// 筋トレのテンプレート
    static var strength: [TrainingPlan] {
        [bodyweightBeginner, upperBody]
    }

    /// 種目を指定セット数くり返すブロック（各セットのあとにレスト）
    private static func sets(_ count: Int, _ exercise: PlanStep, rest seconds: TimeInterval) -> PlanItem {
        .repeatBlock(RepeatBlock(count: count, steps: [
            exercise,
            PlanStep(kind: .rest, end: .time(seconds: seconds)),
        ]))
    }

    static var bodyweightBeginner: TrainingPlan {
        TrainingPlan(name: "自重トレーニング（初級）", kind: .strength, items: [
            sets(3, .exercise("スクワット", reps: 15), rest: 60),
            sets(3, .exercise("腕立て伏せ", reps: 10), rest: 60),
            sets(3, .exercise("プランク", seconds: 30), rest: 45),
        ])
    }

    static var upperBody: TrainingPlan {
        TrainingPlan(name: "上半身", kind: .strength, items: [
            sets(3, .exercise("ベンチプレス", reps: 10, weightKg: 60), rest: 90),
            sets(3, .exercise("ダンベルロウ", reps: 10, weightKg: 20), rest: 90),
            sets(3, .exercise("ショルダープレス", reps: 10, weightKg: 15), rest: 60),
        ])
    }

    private static func pace(_ fastest: String, _ slowest: String) -> PaceTarget {
        PaceTarget(fastestSecondsPerKm: seconds(fastest), slowestSecondsPerKm: seconds(slowest))
    }

    /// "4:30" → 270
    private static func seconds(_ text: String) -> Double {
        let parts = text.split(separator: ":").compactMap { Double($0) }
        guard parts.count == 2 else { return 0 }
        return parts[0] * 60 + parts[1]
    }

    private static var warmup: PlanItem {
        .step(PlanStep(kind: .warmup, end: .time(seconds: 600)))
    }

    private static var cooldown: PlanItem {
        .step(PlanStep(kind: .cooldown, end: .time(seconds: 300)))
    }

    static var interval1kmX5: TrainingPlan {
        TrainingPlan(name: "1km×5 インターバル", items: [
            warmup,
            .repeatBlock(RepeatBlock(count: 5, steps: [
                PlanStep(kind: .run, end: .distance(meters: 1000), paceTarget: pace("4:20", "4:40")),
                PlanStep(kind: .rest, end: .time(seconds: 90), restStyle: .jog),
            ])),
            cooldown,
        ])
    }

    static var interval400mX8: TrainingPlan {
        TrainingPlan(name: "400m×8 インターバル", items: [
            warmup,
            .repeatBlock(RepeatBlock(count: 8, steps: [
                PlanStep(kind: .run, end: .distance(meters: 400), paceTarget: pace("3:50", "4:10")),
                PlanStep(kind: .rest, end: .time(seconds: 60), restStyle: .stand),
            ])),
            cooldown,
        ])
    }

    static var tempoRun: TrainingPlan {
        TrainingPlan(name: "8km ペース走", items: [
            warmup,
            .step(PlanStep(kind: .run, end: .distance(meters: 8000), paceTarget: pace("5:00", "5:15"))),
            cooldown,
        ])
    }

    static var buildUp: TrainingPlan {
        TrainingPlan(name: "9km ビルドアップ走", items: [
            .step(PlanStep(kind: .run, end: .distance(meters: 3000), paceTarget: pace("6:00", "6:20"))),
            .step(PlanStep(kind: .run, end: .distance(meters: 3000), paceTarget: pace("5:30", "5:45"))),
            .step(PlanStep(kind: .run, end: .distance(meters: 3000), paceTarget: pace("5:00", "5:15"))),
            cooldown,
        ])
    }

    static var lsd: TrainingPlan {
        TrainingPlan(name: "LSD 60分", items: [
            .step(PlanStep(kind: .run, end: .time(seconds: 3600), paceTarget: pace("6:30", "7:30"))),
        ])
    }
}
