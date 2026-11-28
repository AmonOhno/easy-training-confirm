import SwiftUI

/// メニュー一覧。作成・編集・削除・並べ替えができる。
struct PlanListView: View {
    @EnvironmentObject private var store: TrainingStore
    @State private var editingPlan: TrainingPlan?

    var body: some View {
        NavigationView {
            List {
                ForEach(store.plans) { plan in
                    Button {
                        editingPlan = plan
                    } label: {
                        PlanRow(plan: plan)
                    }
                }
                .onDelete(perform: store.deletePlans)
                .onMove(perform: store.movePlans)
            }
            .listStyle(InsetGroupedListStyle())
            .navigationTitle("メニュー")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        editingPlan = TrainingPlan(name: "", items: [])
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibility(label: Text("メニューを追加"))
                }
            }
            .sheet(item: $editingPlan) { plan in
                PlanEditorView(plan: plan) { store.upsert($0) }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}
