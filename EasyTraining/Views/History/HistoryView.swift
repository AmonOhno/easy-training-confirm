import SwiftUI

/// ラン記録の一覧。
struct HistoryView: View {
    @EnvironmentObject private var store: TrainingStore

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.dateFormat = "M月d日(E) H:mm"
        return formatter
    }()

    var body: some View {
        NavigationView {
            Group {
                if store.sessions.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "clock")
                            .font(.system(size: 40))
                            .foregroundColor(.secondary)
                        Text("まだ記録がありません")
                            .foregroundColor(.secondary)
                    }
                } else {
                    List {
                        ForEach(store.sessions) { session in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(session.planName ?? "フリーラン")
                                    .font(.headline)
                                Text(Self.dateFormatter.string(from: session.startedAt))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                HStack(spacing: 12) {
                                    Text(Format.distance(session.totalDistanceMeters))
                                    Text(Format.clock(session.runTime))
                                    Text("レスト \(Format.clock(session.restTime))")
                                        .foregroundColor(.secondary)
                                }
                                .font(.subheadline)
                            }
                            .padding(.vertical, 4)
                        }
                        .onDelete(perform: store.deleteSessions)
                    }
                    .listStyle(InsetGroupedListStyle())
                }
            }
            .navigationTitle("履歴")
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}
