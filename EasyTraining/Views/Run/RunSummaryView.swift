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
                    Text(session.startedAt.formatted(.dateTime.month().day().weekday().hour().minute()))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
                .accessibilityElement(children: .combine)
                .padding(.top, 32)

                LazyVGrid(columns: columns, spacing: 24) {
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
                .padding(24)
                .background(Theme.surface, in: .rect(cornerRadius: 24))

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

    private var restCount: Int {
        session.segments.filter { $0.type == .rest }.count
    }
}
