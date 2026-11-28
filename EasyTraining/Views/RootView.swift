import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var modelContext
    /// テンプレートは初回だけ入れる（全部消したあとに復活させない）
    @AppStorage("didSeedTemplates") private var didSeedTemplates = false

    var body: some View {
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
        .task {
            guard !didSeedTemplates else { return }
            PlanSeeder.seedIfNeeded(in: modelContext)
            didSeedTemplates = true
        }
    }
}

#Preview {
    RootView()
        .modelContainer(for: [StoredPlan.self, StoredRunSession.self], inMemory: true)
}
