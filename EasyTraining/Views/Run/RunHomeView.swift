import SwiftUI

/// ランタブのトップ。フリーランかメニューランを選んで開始する。
struct RunHomeView: View {
    @EnvironmentObject private var store: TrainingStore
    @State private var showsNotReady = false

    var body: some View {
        NavigationView {
            List {
                Section(
                    header: Text("フリーラン"),
                    footer: Text("▶︎ を押すだけ。走行とレストは自動で分けて記録します。")
                ) {
                    Button(action: start) {
                        HStack(spacing: 16) {
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 44))
                            VStack(alignment: .leading, spacing: 4) {
                                Text("フリーランを開始")
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                Text("時間・距離・ペースを計測")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }

                Section(
                    header: Text("メニューラン"),
                    footer: Text("選んだメニューを音声案内に従って進めます。")
                ) {
                    if store.plans.isEmpty {
                        Text("メニュータブでメニューを作成してください")
                            .foregroundColor(.secondary)
                    }
                    ForEach(store.plans) { plan in
                        Button(action: start) {
                            HStack {
                                PlanRow(plan: plan)
                                Spacer()
                                Image(systemName: "play.fill")
                            }
                        }
                    }
                }
            }
            .listStyle(InsetGroupedListStyle())
            .navigationTitle("ラン")
            .alert(isPresented: $showsNotReady) {
                Alert(
                    title: Text("準備中"),
                    message: Text("計測機能は次のステップ（Step 2）で実装します。"),
                    dismissButton: .default(Text("OK"))
                )
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private func start() {
        // TODO: Step 2 で RunTracker を使った計測画面へ遷移する
        showsNotReady = true
    }
}
