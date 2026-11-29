import SwiftData
import SwiftUI

/// メニュー一覧（ラン・筋トレを切り替え）。作成・編集・削除・並べ替えができる。
struct PlanListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \StoredPlan.sortOrder) private var allPlans: [StoredPlan]
    @State private var editingPlan: TrainingPlan?
    @State private var kind: PlanKind = .run

    private var plans: [StoredPlan] { allPlans.filter { $0.kind == kind } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("種類", selection: $kind) {
                        ForEach(PlanKind.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section {
                    ForEach(plans) { stored in
                        Button {
                            editingPlan = stored.plan
                        } label: {
                            PlanRow(plan: stored.plan)
                        }
                    }
                    .onDelete(perform: delete)
                    .onMove(perform: move)
                }
            }
            .listStyle(.insetGrouped)
            .themedList()
            .overlay {
                if plans.isEmpty {
                    ContentUnavailableView(
                        "\(kind.displayName)のメニューがありません",
                        systemImage: "list.bullet",
                        description: Text("右上の ＋ から作成できます")
                    )
                }
            }
            .navigationTitle("メニュー")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("\(kind.displayName)のメニューを追加", systemImage: "plus") {
                        editingPlan = TrainingPlan(name: "", kind: kind, items: [])
                    }
                }
            }
            .sheet(item: $editingPlan) { plan in
                PlanEditorView(plan: plan, onSave: save)
            }
        }
    }

    private func save(_ plan: TrainingPlan) {
        if let stored = allPlans.first(where: { $0.id == plan.id }) {
            stored.update(from: plan)
        } else {
            let nextOrder = (allPlans.map(\.sortOrder).max() ?? -1) + 1
            modelContext.insert(StoredPlan(plan: plan, sortOrder: nextOrder))
        }
    }

    private func delete(at offsets: IndexSet) {
        let visible = plans
        for index in offsets {
            modelContext.delete(visible[index])
        }
    }

    /// 表示中の種類の中で並べ替える（もう一方の種類の並び順は変えない）
    private func move(from source: IndexSet, to destination: Int) {
        let visible = plans
        let slots = visible.map(\.sortOrder).sorted()
        var reordered = visible
        reordered.move(fromOffsets: source, toOffset: destination)
        for (index, stored) in reordered.enumerated() {
            stored.sortOrder = slots[index]
        }
    }
}
