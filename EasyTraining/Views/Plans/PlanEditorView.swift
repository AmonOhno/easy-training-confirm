import SwiftUI

/// メニューの作成・編集画面。編集はコピー（draft）に対して行い、保存時に反映する。
struct PlanEditorView: View {
    @Environment(\.presentationMode) private var presentationMode
    @State private var draft: TrainingPlan
    @State private var editingStep: EditingStep?
    private let isNew: Bool
    private let onSave: (TrainingPlan) -> Void

    /// シートで編集するステップ（ID で特定する）
    private struct EditingStep: Identifiable {
        let id: UUID
    }

    init(plan: TrainingPlan, onSave: @escaping (TrainingPlan) -> Void) {
        _draft = State(initialValue: plan)
        isNew = plan.items.isEmpty && plan.name.isEmpty
        self.onSave = onSave
    }

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("メニュー名")) {
                    TextField("例：1km×5 インターバル", text: $draft.name)
                }

                Section(header: Text("ステップ"), footer: Text(draft.summaryText)) {
                    if draft.items.isEmpty {
                        Text("下のボタンからステップを追加してください")
                            .foregroundColor(.secondary)
                    }
                    ForEach(draft.items) { item in
                        itemRow(item)
                    }
                    .onDelete { draft.items.remove(atOffsets: $0) }
                    .onMove { draft.items.move(fromOffsets: $0, toOffset: $1) }
                }

                Section {
                    Button(action: addStep) {
                        Label("ステップを追加", systemImage: "plus.circle")
                    }
                    Button(action: addRepeatBlock) {
                        Label("繰り返しブロックを追加", systemImage: "repeat")
                    }
                }
            }
            .listStyle(InsetGroupedListStyle())
            .navigationTitle(isNew ? "新しいメニュー" : "メニューを編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", action: close)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        var plan = draft
                        plan.name = plan.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(plan)
                        close()
                    }
                    .disabled(!canSave)
                }
                ToolbarItem(placement: .bottomBar) {
                    EditButton()
                }
            }
            .sheet(item: $editingStep) { target in
                if let step = draft.step(id: target.id) {
                    StepEditorView(step: step) { draft.updateStep($0) }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !draft.flattenedSteps().isEmpty
    }

    @ViewBuilder
    private func itemRow(_ item: PlanItem) -> some View {
        switch item {
        case .step(let step):
            Button {
                editingStep = EditingStep(id: step.id)
            } label: {
                StepRow(step: step)
            }
        case .repeatBlock(let block):
            RepeatBlockRow(
                block: block,
                onChangeCount: { draft.setRepeatCount($0, forBlock: block.id) },
                onEditStep: { editingStep = EditingStep(id: $0) },
                onDeleteStep: { draft.removeStep(id: $0, fromBlock: block.id) },
                onAddStep: {
                    let step = PlanStep(kind: .rest, end: .time(seconds: 60), restStyle: .jog)
                    draft.appendStep(step, toBlock: block.id)
                    editingStep = EditingStep(id: step.id)
                }
            )
        }
    }

    private func addStep() {
        let step = PlanStep(kind: .run, end: .distance(meters: 1000))
        draft.items.append(.step(step))
        editingStep = EditingStep(id: step.id)
    }

    private func addRepeatBlock() {
        draft.items.append(.repeatBlock(RepeatBlock(count: 5, steps: [
            PlanStep(kind: .run, end: .distance(meters: 1000)),
            PlanStep(kind: .rest, end: .time(seconds: 90), restStyle: .jog),
        ])))
    }

    private func close() {
        presentationMode.wrappedValue.dismiss()
    }
}

/// 繰り返しブロックの行。回数の変更、中のステップの編集・追加・削除ができる。
private struct RepeatBlockRow: View {
    let block: RepeatBlock
    let onChangeCount: (Int) -> Void
    let onEditStep: (UUID) -> Void
    let onDeleteStep: (UUID) -> Void
    let onAddStep: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Stepper(
                value: Binding(get: { block.count }, set: onChangeCount),
                in: 1...50
            ) {
                Label("繰り返し ×\(block.count)", systemImage: "repeat")
                    .font(.headline)
            }

            ForEach(block.steps) { step in
                HStack {
                    Button {
                        onEditStep(step.id)
                    } label: {
                        StepRow(step: step)
                    }
                    .buttonStyle(BorderlessButtonStyle())
                    Spacer()
                    Button {
                        onDeleteStep(step.id)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundColor(.red)
                    }
                    .buttonStyle(BorderlessButtonStyle())
                    .accessibility(label: Text("\(step.kind.displayName)を削除"))
                }
                .padding(.leading, 16)
            }

            Button(action: onAddStep) {
                Label("ブロックにステップを追加", systemImage: "plus")
                    .font(.subheadline)
            }
            .buttonStyle(BorderlessButtonStyle())
            .padding(.leading, 16)
        }
        .padding(.vertical, 4)
    }
}
