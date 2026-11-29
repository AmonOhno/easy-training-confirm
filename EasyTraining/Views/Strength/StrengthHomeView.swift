import SwiftData
import SwiftUI

/// 筋トレタブのトップ。筋トレのメニューを選んで始める。
struct StrengthHomeView: View {
    @Environment(RunTracker.self) private var tracker
    @Query(sort: \StoredPlan.sortOrder) private var allPlans: [StoredPlan]

    private var plans: [StoredPlan] { allPlans.filter { $0.kind == .strength } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(plans) { stored in
                        Button {
                            tracker.start(plan: stored.plan)
                        } label: {
                            HStack {
                                PlanRow(plan: stored.plan)
                                Spacer()
                                Image(systemName: "play.fill")
                                    .foregroundStyle(Theme.accent)
                                    .accessibilityHidden(true)
                            }
                        }
                        .accessibilityHint("このメニューで筋トレを始めます")
                    }
                } header: {
                    Text("メニュー")
                } footer: {
                    Text("種目・重量・回数・セット数・レストを、音声で案内します。メニューはメニュータブで作成・編集できます。")
                        .foregroundStyle(Theme.textSecondary)
                }

                Section {
                    LabeledContent("1回押し", value: "セット完了・次へ")
                    LabeledContent("2回押し", value: "今の状況と次の種目")
                    LabeledContent("3回押し", value: "一時停止・再開")
                } header: {
                    Text("イヤホン操作")
                } footer: {
                    Text("音楽を再生中は、イヤホンのボタンは音楽の操作になります。そのときは画面のボタンで操作してください。筋トレ中は画面が自動でロックされないようにしています。")
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .listStyle(.insetGrouped)
            .themedList()
            .overlay {
                if plans.isEmpty {
                    ContentUnavailableView(
                        "筋トレのメニューがありません",
                        systemImage: "dumbbell",
                        description: Text("メニュータブで「筋トレ」を選んで作成できます")
                    )
                }
            }
            .navigationTitle("筋トレ")
        }
    }
}
