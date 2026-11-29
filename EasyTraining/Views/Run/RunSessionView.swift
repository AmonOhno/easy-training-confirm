import SwiftData
import SwiftUI

/// ラン中の計測画面。終了後は記録のまとめを表示する。
struct RunSessionView: View {
    @Environment(RunTracker.self) private var tracker
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if let session = tracker.finishedSession {
                RunSummaryView(
                    session: session,
                    onSave: {
                        modelContext.insert(StoredRunSession(session: session))
                        tracker.reset()
                    },
                    onDiscard: { tracker.reset() }
                )
            } else {
                LiveRunView()
            }
        }
    }
}

/// 計測中の表示。
private struct LiveRunView: View {
    @Environment(RunTracker.self) private var tracker
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .largeTitle) private var heroFontSize: CGFloat = 76
    @State private var confirmsFinish = false

    var body: some View {
        // 0.25秒ごとに表示を更新する（秒の変わり目に合わせて、残り時間が一定の間隔で減るようにする）
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let snapshot = tracker.snapshot(at: context.date)
            let guided = tracker.guidedStatus(at: context.date)
            VStack(spacing: 24) {
                StatusBadge(
                    snapshot: snapshot,
                    isMenuRun: tracker.isMenuRun,
                    isStrength: tracker.isStrength,
                    stepKind: guided?.step.step.kind
                )

                if tracker.locationStatus == .denied && !tracker.isStrength {
                    locationDeniedBanner
                }

                Spacer(minLength: 0)

                if let guided {
                    GuidedStepCard(status: guided, currentPace: snapshot.currentPace)
                } else {
                    VStack(spacing: 4) {
                        Text(Format.clock(snapshot.runTime))
                            .font(.system(size: heroFontSize, weight: .thin))
                            .monospacedDigit()
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)
                            .foregroundStyle(Theme.textPrimary)
                        Text("走行時間")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("走行時間 \(SpeechText.duration(snapshot.runTime))")
                }

                Divider().overlay(Theme.accent.opacity(0.4))

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) { metrics(snapshot) }
                    VStack(spacing: 16) { metrics(snapshot) }
                }

                Spacer(minLength: 0)

                controls(for: snapshot.state)

                if tracker.isEarphoneControlActive {
                    Text(tracker.isStrength
                         ? "イヤホン：1回押しでセット完了・次へ、2回押しで今の状況、3回押しで一時停止／再開"
                         : tracker.isMenuRun
                         ? "イヤホン：1回押しで一時停止／再開、2回押しで次のステップへ、一時停止中に3回押しで終了"
                         : "イヤホン：1回押しで一時停止／再開、2回押しで現在の状況、一時停止中に3回押しで終了")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                } else if tracker.earphoneControlEnabled {
                    Text("音楽の再生中のため、イヤホンのボタンは音楽の操作になります")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(24)
        }
        .confirmationDialog(
            tracker.isStrength ? "トレーニングを終了しますか？" : "ランを終了しますか？",
            isPresented: $confirmsFinish,
            titleVisibility: .visible
        ) {
            Button("終了する", role: .destructive) { tracker.finish() }
            Button("続ける", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func metrics(_ snapshot: RunRecorder.Snapshot) -> some View {
        if tracker.isStrength {
            strengthMetrics(snapshot)
        } else {
            runMetrics(snapshot)
        }
    }

    /// 筋トレ：経過時間と終えたセット数
    @ViewBuilder
    private func strengthMetrics(_ snapshot: RunRecorder.Snapshot) -> some View {
        let currentIndex = tracker.guidedStatus().map { $0.step.index } ?? 0
        let doneSets = tracker.guide?.steps.prefix(currentIndex).filter { $0.step.kind == .exercise }.count ?? 0
        let totalSets = tracker.guide?.steps.filter { $0.step.kind == .exercise }.count ?? 0
        MetricView(
            title: "経過時間",
            value: Format.clock(snapshot.elapsedTime),
            spokenValue: SpeechText.duration(snapshot.elapsedTime)
        )
        MetricView(
            title: "セット",
            value: "\(doneSets) / \(totalSets)",
            spokenValue: "\(totalSets)セット中 \(doneSets)セット完了"
        )
    }

    @ViewBuilder
    private func runMetrics(_ snapshot: RunRecorder.Snapshot) -> some View {
        if tracker.isMenuRun {
            MetricView(
                title: "走行時間",
                value: Format.clock(snapshot.runTime),
                spokenValue: SpeechText.duration(snapshot.runTime)
            )
        }
        MetricView(
            title: "距離",
            value: Format.distance(snapshot.distanceMeters),
            spokenValue: SpeechText.distance(snapshot.distanceMeters)
        )
        MetricView(
            title: "平均ペース",
            value: snapshot.averagePace.map { "\(Format.pace($0))/km" } ?? "--",
            spokenValue: snapshot.averagePace.map(SpeechText.pace) ?? "不明"
        )
        if snapshot.state == .running {
            MetricView(
                title: "現在ペース",
                value: snapshot.currentPace.map { "\(Format.pace($0))/km" } ?? "--",
                spokenValue: snapshot.currentPace.map(SpeechText.pace) ?? "不明"
            )
        } else {
            MetricView(
                title: "レスト",
                value: Format.clock(snapshot.currentSegmentDuration),
                spokenValue: SpeechText.duration(snapshot.currentSegmentDuration)
            )
        }
    }

    /// 筋トレの主ボタンの名前（種目なら「セット完了」、レストなら「レストを終える」）
    private var primaryStrengthLabel: String {
        tracker.guidedStatus()?.step.step.kind == .rest ? "レストを終える" : "セット完了"
    }

    @ViewBuilder
    private func controls(for state: RunRecorder.State) -> some View {
        switch state {
        case .running, .autoResting:
            if tracker.isStrength {
                // 筋トレは「セット完了」がいちばん多い操作なので大きく
                VStack(spacing: 12) {
                    Button(primaryStrengthLabel, systemImage: "checkmark") { tracker.skipStep() }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("一時停止", systemImage: "pause.fill") { tracker.pause() }
                        .buttonStyle(SecondaryButtonStyle())
                }
            } else if tracker.isMenuRun {
                HStack(spacing: 16) {
                    Button("一時停止", systemImage: "pause.fill") { tracker.pause() }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("次へ", systemImage: "forward.end.fill") { tracker.skipStep() }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityHint("今のステップを終えて、次のステップに進みます")
                }
            } else {
                Button("一時停止", systemImage: "pause.fill") { tracker.pause() }
                    .buttonStyle(PrimaryButtonStyle())
            }
        case .paused:
            HStack(spacing: 16) {
                Button("再開", systemImage: "play.fill") { tracker.resume() }
                    .buttonStyle(PrimaryButtonStyle())
                Button("終了", systemImage: "stop.fill") { confirmsFinish = true }
                    .buttonStyle(SecondaryButtonStyle())
            }
        case .idle, .finished:
            EmptyView()
        }
    }

    private var locationDeniedBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("位置情報が許可されていません", systemImage: "location.slash")
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text("距離とペースを計測するには、設定アプリで位置情報を「使用中のみ」以上にしてください。時間は計測を続けています。")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
            Button("設定を開く") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: .rect(cornerRadius: 16))
    }
}

/// 状態の表示（走行中・レスト中・一時停止中）。
private struct StatusBadge: View {
    let snapshot: RunRecorder.Snapshot
    var isMenuRun = false
    var isStrength = false
    /// メニューランの今のステップの種類
    var stepKind: StepKind?

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.headline)
            .foregroundStyle(snapshot.state == .running ? Theme.onAccent : Theme.textPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(snapshot.state == .running ? Theme.accent : Theme.surface, in: .capsule)
            .accessibilityLabel("状態：\(title)")
    }

    private var title: String {
        switch snapshot.state {
        case .running where stepKind == .rest: return "レスト"
        case .running where isStrength: return "トレーニング中"
        case .running: return "走行中"
        case .autoResting where isMenuRun: return "一時停止中（停止を検知）"
        case .autoResting: return "レスト中（自動検知）"
        case .paused: return "一時停止中"
        case .idle: return "待機中"
        case .finished: return "終了"
        }
    }

    private var symbol: String {
        switch snapshot.state {
        case .running where stepKind == .rest: return "pause.circle"
        case .running where isStrength: return "dumbbell"
        case .running: return "figure.run"
        case .autoResting: return "figure.stand"
        case .paused: return "pause.fill"
        case .idle, .finished: return "flag.checkered"
        }
    }
}

/// 数値1つ分の表示。
struct MetricView: View {
    let title: String
    let value: String
    /// VoiceOver で読み上げる値
    let spokenValue: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title2.weight(.light))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
            Text(title)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(spokenValue)")
    }
}
