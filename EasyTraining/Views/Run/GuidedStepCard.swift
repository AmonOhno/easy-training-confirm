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
                VStack(spacing: 6) {
                    HStack {
                        Text("目標 \(Format.paceRange(target))")
                        Spacer()
                        Text("現在 \(currentPace.map { "\(Format.pace($0))/km" } ?? "--")")
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if let projection = status.projection, let text = projectionText(projection) {
                        HStack {
                            Text(text)
                            Spacer()
                            if projection.isBehind {
                                // 色だけに頼らず、言葉でも伝える
                                Label("遅れ気味", systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Theme.accent)
                            } else if projection.projectedSeconds != nil || projection.projectedMeters != nil {
                                Label(
                                    GuidedSessionEngine.isComfortable(projection) ? "余裕あり" : "順調",
                                    systemImage: "checkmark.circle.fill"
                                )
                                .foregroundStyle(Theme.accent)
                            }
                        }
                    }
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

    /// 予想と目標（例：「予想 40:35 ／ 目標 40:00」「予想 8.20 km ／ 目標 8.50 km」）
    private func projectionText(_ projection: GuidedSessionEngine.Projection) -> String? {
        if let target = projection.targetSeconds {
            let projected = projection.projectedSeconds.map { Format.clock($0) } ?? "--"
            return "予想 \(projected) ／ 目標 \(Format.clock(target))"
        }
        if let target = projection.targetMeters {
            let projected = projection.projectedMeters.map { Format.distance($0) } ?? "--"
            return "予想 \(projected) ／ 目標 \(Format.distance(target))"
        }
        return nil
    }

    private func paceAccessibilityLabel(_ target: PaceTarget) -> String {
        var text = "目標ペース \(SpeechText.pace(target.fastestSecondsPerKm))から\(SpeechText.pace(target.slowestSecondsPerKm))"
        if let currentPace { text += "、現在 \(SpeechText.pace(currentPace))" }
        guard let projection = status.projection else { return text }
        if let target = projection.targetSeconds, let projected = projection.projectedSeconds {
            text += "、予想タイム \(SpeechText.duration(projected))、目標タイム \(SpeechText.duration(target))"
        } else if let target = projection.targetMeters, let projected = projection.projectedMeters {
            text += "、予想距離 \(SpeechText.distance(projected))、目標距離 \(SpeechText.distance(target))"
        } else {
            return text
        }
        text += projection.isBehind
            ? "、遅れ気味"
            : (GuidedSessionEngine.isComfortable(projection) ? "、余裕あり" : "、順調")
        return text
    }
}
