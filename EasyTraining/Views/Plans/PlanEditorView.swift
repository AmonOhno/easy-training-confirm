import SwiftUI

/// メニューの作成・編集画面。編集はコピー（draft）に対して行い、保存時に反映する。
struct PlanEditorView: View {
    @Environment(\.dismiss) private var dismiss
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
        NavigationStack {
            List {
                Section("メニュー名") {
                    TextField("例：1km×5 インターバル", text: $draft.name)
                }

                Section {
                    if draft.items.isEmpty {
                        Text("下のボタンからステップを追加してください")
                            .foregroundStyle(Theme.textSecondary)
                    }
                    ForEach(draft.items) { item in
                        itemRow(item)
                    }
                    .onDelete { draft.items.remove(atOffsets: $0) }
                    .onMove { draft.items.move(fromOffsets: $0, toOffset: $1) }
                } header: {
                    Text("ステップ")
                } footer: {
                    Text(draft.summaryText)
                }

                Section {
                    if draft.kind == .strength {
                        Button("種目を追加（3セット）", systemImage: "dumbbell", action: addExerciseSets)
                        Button("レストを追加", systemImage: "pause.circle", action: addRest)
                    } else {
                        Button("ステップを追加", systemImage: "plus.circle", action: addStep)
                        Button("繰り返しブロックを追加", systemImage: "repeat", action: addRepeatBlock)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .themedList()
            .navigationTitle(isNew ? "新しいメニュー" : "メニューを編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        var plan = draft
                        plan.name = plan.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(plan)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
                ToolbarItem(placement: .bottomBar) {
                    EditButton()
                }
            }
            .sheet(item: $editingStep) { target in
                if let step = draft.step(id: target.id) {
                    StepEditorView(step: step, planKind: draft.kind) { draft.updateStep($0) }
                }
            }
        }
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
                countLabel: draft.kind == .strength ? "\(block.count)セット" : "繰り返し ×\(block.count)",
                onChangeCount: { draft.setRepeatCount($0, forBlock: block.id) },
                onEditStep: { editingStep = EditingStep(id: $0) },
                onDeleteStep: { draft.removeStep(id: $0, fromBlock: block.id) },
                onAddStep: {
                    let step = draft.kind == .strength
                        ? PlanStep(kind: .rest, end: .time(seconds: 60))
                        : PlanStep(kind: .rest, end: .time(seconds: 60), restStyle: .jog)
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

    /// 筋トレ：種目と、セット間のレストを3セット分
    private func addExerciseSets() {
        let exercise = PlanStep.exercise("", reps: 10)
        draft.items.append(.repeatBlock(RepeatBlock(count: 3, steps: [
            exercise,
            PlanStep(kind: .rest, end: .time(seconds: 90)),
        ])))
        editingStep = EditingStep(id: exercise.id)
    }

    /// 筋トレ：種目と種目のあいだのレスト
    private func addRest() {
        let rest = PlanStep(kind: .rest, end: .time(seconds: 120))
        draft.items.append(.step(rest))
        editingStep = EditingStep(id: rest.id)
    }

    private func addRepeatBlock() {
        draft.items.append(.repeatBlock(RepeatBlock(count: 5, steps: [
            PlanStep(kind: .run, end: .distance(meters: 1000)),
            PlanStep(kind: .rest, end: .time(seconds: 90), restStyle: .jog),
        ])))
    }
}

/// 繰り返しブロックの行。回数の変更、中のステップの編集・追加・削除ができる。
private struct RepeatBlockRow: View {
    let block: RepeatBlock
    /// 例：「繰り返し ×5」「3セット」
    let countLabel: String
    let onChangeCount: (Int) -> Void
    let onEditStep: (UUID) -> Void
    let onDeleteStep: (UUID) -> Void
    let onAddStep: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Stepper(
                onIncrement: { onChangeCount(min(block.count + 1, 50)) },
                onDecrement: { onChangeCount(max(block.count - 1, 1)) }
            ) {
                Label(countLabel, systemImage: "repeat")
                    .font(.headline)
            }

            ForEach(block.steps) { step in
                HStack {
                    Button {
                        onEditStep(step.id)
                    } label: {
                        StepRow(step: step)
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                    Button("\(step.displayName)を削除", systemImage: "minus.circle.fill", role: .destructive) {
                        onDeleteStep(step.id)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
                .padding(.leading, 16)
            }

            Button("ブロックにステップを追加", systemImage: "plus", action: onAddStep)
                .font(.subheadline)
                .buttonStyle(.borderless)
                .padding(.leading, 16)
        }
        .padding(.vertical, 4)
    }
}
