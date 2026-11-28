import SwiftData
import SwiftUI

/// メニュー一覧。作成・編集・削除・並べ替えができる。
struct PlanListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \StoredPlan.sortOrder) private var plans: [StoredPlan]
    @State private var editingPlan: TrainingPlan?

    var body: some View {
        NavigationStack {
            List {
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
            .listStyle(.insetGrouped)
            .themedList()
            .overlay {
                if plans.isEmpty {
                    ContentUnavailableView(
                        "メニューがありません",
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
                    Button("メニューを追加", systemImage: "plus") {
                        editingPlan = TrainingPlan(name: "", items: [])
                    }
                }
            }
            .sheet(item: $editingPlan) { plan in
                PlanEditorView(plan: plan, onSave: save)
            }
        }
    }

    private func save(_ plan: TrainingPlan) {
        if let stored = plans.first(where: { $0.id == plan.id }) {
            stored.update(from: plan)
        } else {
            let nextOrder = (plans.map(\.sortOrder).max() ?? -1) + 1
            modelContext.insert(StoredPlan(plan: plan, sortOrder: nextOrder))
        }
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(plans[index])
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        var reordered = plans
        reordered.move(fromOffsets: source, toOffset: destination)
        for (index, stored) in reordered.enumerated() {
            stored.sortOrder = index
        }
    }
}
