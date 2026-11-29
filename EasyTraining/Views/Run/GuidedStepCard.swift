import SwiftUI

/// メニューランの今のステップ（残り・目標ペース・次のステップ）。
struct GuidedStepCard: View {
    let status: GuidedSessionEngine.Status
    let currentPace: Double?
    @ScaledMetric(relativeTo: .largeTitle) private var heroFontSize: CGFloat = 68

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Label(status.step.title, systemImage: status.step.step.kind.symbolName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(status.position) / \(status.total)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityLabel("ステップ \(status.position)、全\(status.total)")
            }

            VStack(spacing: 4) {
                Text(mainValue)
                    .font(.system(size: heroFontSize, weight: .thin))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(Theme.textPrimary)
                Text(mainLabel)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(mainLabel) \(spokenMainValue)")

            if let fraction = status.fraction {
                ProgressView(value: fraction)
                    .tint(Theme.accent)
                    .accessibilityLabel("ステップの進み具合")
                    .accessibilityValue("\(Int(fraction * 100))パーセント")
            }

            if let target = status.step.step.paceTarget {
                HStack {
                    Text("目標 \(Format.paceRange(target))")
                    Spacer()
                    Text("現在 \(currentPace.map { "\(Format.pace($0))/km" } ?? "--")\(paceJudgementSuffix(target))")
                        .foregroundStyle(paceColor(target))
                }
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(paceAccessibilityLabel(target))
            }

            if let next = status.next {
                HStack(spacing: 8) {
                    Text("次")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Theme.accent, in: .capsule)
                    Text("\(next.title)　\(next.step.detailText)")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            } else {
                Text("最後のステップです")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(20)
        .background(Theme.surface, in: .rect(cornerRadius: 24))
    }

    // MARK: 表示内容

    /// 回数で行う筋トレの種目か
    private var isRepExercise: Bool {
        status.step.step.kind == .exercise && status.remainingSeconds == nil
    }

    private var mainValue: String {
        if isRepExercise { return "\(status.step.step.reps ?? 0)回" }
        if let meters = status.remainingMeters { return Format.distance(meters) }
        if let seconds = status.remainingSeconds { return Format.clock(seconds.rounded(.up)) }
        return Format.clock(status.progress.elapsedSeconds)
    }

    private var spokenMainValue: String {
        if isRepExercise { return "\(status.step.step.reps ?? 0)回" }
        if let meters = status.remainingMeters { return SpeechText.distance(meters) }
        if let seconds = status.remainingSeconds { return SpeechText.duration(seconds.rounded(.up)) }
        return SpeechText.duration(status.progress.elapsedSeconds)
    }

    private var mainLabel: String {
        if isRepExercise { return status.step.step.weightText }
        if status.step.step.kind == .exercise { return "残り・\(status.step.step.weightText)" }
        return status.remainingMeters != nil || status.remainingSeconds != nil ? "残り" : "経過（次へ進むまで）"
    }

    /// 目標の範囲内ならアクセント色。色だけに頼らないよう、読み上げでは言葉でも伝える
    private func paceColor(_ target: PaceTarget) -> Color {
        guard let currentPace, !target.contains(currentPace) else { return Theme.textPrimary }
        return Theme.accent
    }

    private func paceJudgementSuffix(_ target: PaceTarget) -> String {
        guard let currentPace, !target.contains(currentPace) else { return "" }
        return currentPace < target.fastestSecondsPerKm ? "（速い）" : "（遅い）"
    }

    private func paceAccessibilityLabel(_ target: PaceTarget) -> String {
        let goal = "目標ペース \(SpeechText.pace(target.fastestSecondsPerKm))から\(SpeechText.pace(target.slowestSecondsPerKm))"
        guard let currentPace else { return goal }
        let judgement: String
        if target.contains(currentPace) {
            judgement = "目標の範囲内"
        } else if currentPace < target.fastestSecondsPerKm {
            judgement = "速すぎ"
        } else {
            judgement = "遅すぎ"
        }
        return "\(goal)、現在 \(SpeechText.pace(currentPace))、\(judgement)"
    }
}
