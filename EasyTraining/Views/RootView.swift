import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(RunTracker.self) private var tracker
    @Environment(\.modelContext) private var modelContext
    /// テンプレートは初回だけ入れる（全部消したあとに復活させない）
    @AppStorage("didSeedTemplates") private var didSeedTemplates = false

    var body: some View {
        @Bindable var tracker = tracker

        TabView {
            Tab("ラン", systemImage: "figure.run") {
                RunHomeView()
            }
            Tab("メニュー", systemImage: "list.bullet") {
                PlanListView()
            }
            Tab("履歴", systemImage: "clock") {
                HistoryView()
            }
        }
        // どのタブにいても、イヤホンで開始したら計測画面を出す
        .fullScreenCover(isPresented: $tracker.isSessionPresented) {
            RunSessionView()
                .environment(tracker)
                .environment(\.modelContext, modelContext)
                .tint(Theme.accent)
        }
        .task {
            guard !didSeedTemplates else { return }
            PlanSeeder.seedIfNeeded(in: modelContext)
            didSeedTemplates = true
        }
    }
}

#Preview {
    RootView()
        .environment(RunTracker())
        .modelContainer(for: [StoredPlan.self, StoredRunSession.self], inMemory: true)
}
