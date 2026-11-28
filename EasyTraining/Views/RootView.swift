import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            RunHomeView()
                .tabItem { Label("ラン", systemImage: "figure.walk") }
            PlanListView()
                .tabItem { Label("メニュー", systemImage: "list.bullet") }
            HistoryView()
                .tabItem { Label("履歴", systemImage: "clock") }
        }
    }
}
