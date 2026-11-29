import SwiftUI

/// ラン終了後のまとめ。保存か破棄を選ぶ。
struct RunSummaryView: View {
    let session: RunSession
    let onSave: () -> Void
    let onDiscard: () -> Void

    @State private var confirmsDiscard = false

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 16)]

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                VStack(spacing: 8) {
                    Text("お疲れさまでした")
                        .font(.largeTitle.weight(.light))
                        .foregroundStyle(Theme.textPrimary)
                    if let planName = session.planName {
                        Text(planName)
                            .font(.headline)
                            .foregroundStyle(Theme.accent)
                    }
                    Text(session.startedAt.formatted(.dateTime.month().day().weekday().hour().minute()))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
                .accessibilityElement(children: .combine)
                .padding(.top, 32)

                LazyVGrid(columns: columns, spacing: 24) {
                    if session.isStrength {
                        strengthMetrics
                    } else {
                        runMetrics
                    }
                }
                .padding(24)
                .background(Theme.surface, in: .rect(cornerRadius: 24))

                if !session.stepResults.isEmpty {
                    StepResultsView(results: session.stepResults)
                }

                VStack(spacing: 16) {
                    Button("記録を保存", systemImage: "square.and.arrow.down", action: onSave)
                        .buttonStyle(PrimaryButtonStyle())
                    Button("破棄", systemImage: "trash") { confirmsDiscard = true }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
            .padding(24)
        }
        .confirmationDialog("この記録を破棄しますか？", isPresented: $confirmsDiscard, titleVisibility: .visible) {
            Button("破棄する", role: .destructive, action: onDiscard)
            Button("キャンセル", role: .cancel) {}
        }
    }

    /// 筋トレのまとめ
    @ViewBuilder
    private var strengthMetrics: some View {
        MetricView(
            title: "時間",
            value: Format.clock(session.elapsedTime),
            spokenValue: SpeechText.duration(session.elapsedTime)
        )
        MetricView(
            title: "セット",
            value: "\(session.completedSetCount)",
            spokenValue: "\(session.completedSetCount)セット"
        )
        MetricView(
            title: "レスト",
            value: Format.clock(session.restTime),
            spokenValue: SpeechText.duration(session.restTime)
        )
    }

    /// ランのまとめ
    @ViewBuilder
    private var runMetrics: some View {
        MetricView(
            title: "距離",
            value: Format.distance(session.totalDistanceMeters),
            spokenValue: SpeechText.distance(session.totalDistanceMeters)
        )
        MetricView(
            title: "走行時間",
            value: Format.clock(session.runTime),
            spokenValue: SpeechText.duration(session.runTime)
        )
        MetricView(
            title: "平均ペース",
            value: session.averageRunPaceSecondsPerKm.map { "\(Format.pace($0))/km" } ?? "--",
            spokenValue: session.averageRunPaceSecondsPerKm.map(SpeechText.pace) ?? "不明"
        )
        MetricView(
            title: "レスト",
            value: Format.clock(session.restTime),
            spokenValue: SpeechText.duration(session.restTime)
        )
        MetricView(
            title: "経過時間",
            value: Format.clock(session.elapsedTime),
            spokenValue: SpeechText.duration(session.elapsedTime)
        )
        MetricView(
            title: "レスト回数",
            value: "\(restCount)回",
            spokenValue: "\(restCount)回"
        )
    }

    private var restCount: Int {
        session.segments.filter { $0.type == .rest }.count
    }
}

/// メニューランのステップごとの予定と実績。
struct StepResultsView: View {
    let results: [StepResult]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ステップごとの記録")
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            ForEach(results) { result in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.title)
                            .foregroundStyle(Theme.textPrimary)
                        Text("予定 \(planned(result))")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(actual(result))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                        if let pace = result.pace {
                            Text("\(Format.pace(pace))/km")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityText(result))
                if result.id != results.last?.id {
                    Divider()
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: .rect(cornerRadius: 24))
    }

    private func planned(_ result: StepResult) -> String {
        switch result.plannedEnd {
        case .distance(let meters): return Format.compactDistance(meters)
        case .time(let seconds): return Format.compactDuration(seconds)
        case .manual, nil: return "ボタンで完了"
        }
    }

    private func actual(_ result: StepResult) -> String {
        result.distanceMeters >= 10
            ? "\(Format.distance(result.distanceMeters))  \(Format.clock(result.duration))"
            : Format.clock(result.duration)
    }

    private func accessibilityText(_ result: StepResult) -> String {
        var text = "\(result.title)、予定 \(planned(result))、実績 \(SpeechText.duration(result.duration))"
        if result.distanceMeters >= 10 { text += "、\(SpeechText.distance(result.distanceMeters))" }
        if let pace = result.pace { text += "、\(SpeechText.pace(pace))" }
        return text
    }
}
