import SwiftData
import SwiftUI

/// ラン記録の一覧。
struct HistoryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \StoredRunSession.startedAt, order: .reverse)
    private var sessions: [StoredRunSession]

    var body: some View {
        NavigationStack {
            List {
                ForEach(sessions) { session in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.planName ?? "フリーラン")
                            .font(.headline)
                        Text(session.startedAt.formatted(
                            .dateTime.month().day().weekday().hour().minute()
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            Text(Format.distance(session.totalDistanceMeters))
                            Text(Format.clock(session.runTime))
                            Text("レスト \(Format.clock(session.restTime))")
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        .monospacedDigit()
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { offsets in
                    for index in offsets {
                        modelContext.delete(sessions[index])
                    }
                }
            }
            .listStyle(.insetGrouped)
            .overlay {
                if sessions.isEmpty {
                    ContentUnavailableView(
                        "まだ記録がありません",
                        systemImage: "clock",
                        description: Text("ランを終えるとここに記録が並びます")
                    )
                }
            }
            .navigationTitle("履歴")
        }
    }
}
