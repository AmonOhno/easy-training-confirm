import SwiftData
import SwiftUI

/// ランタブのトップ。フリーランかメニューランを選んで開始する。
struct RunHomeView: View {
    @Query(sort: \StoredPlan.sortOrder) private var plans: [StoredPlan]
    @State private var showsNotReady = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(action: start) {
                        HStack(spacing: 16) {
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 44))
                            VStack(alignment: .leading, spacing: 4) {
                                Text("フリーランを開始")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("時間・距離・ペースを計測")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                } header: {
                    Text("フリーラン")
                } footer: {
                    Text("▶︎ を押すだけ。走行とレストは自動で分けて記録します。")
                }

                Section {
                    if plans.isEmpty {
                        Text("メニュータブでメニューを作成してください")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(plans) { stored in
                        Button(action: start) {
                            HStack {
                                PlanRow(plan: stored.plan)
                                Spacer()
                                Image(systemName: "play.fill")
                            }
                        }
                    }
                } header: {
                    Text("メニューラン")
                } footer: {
                    Text("選んだメニューを音声案内に従って進めます。")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("ラン")
            .alert("準備中", isPresented: $showsNotReady) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("計測機能は次のステップ（Step 2）で実装します。")
            }
        }
    }

    private func start() {
        // TODO: Step 2 で RunTracker を使った計測画面へ遷移する
        showsNotReady = true
    }
}
