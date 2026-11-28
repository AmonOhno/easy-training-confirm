import SwiftUI

/// メニュー一覧の1行。
struct PlanRow: View {
    let plan: TrainingPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(plan.name)
                .font(.headline)
                .foregroundColor(.primary)
            Text(plan.summaryText)
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
}

/// ステップの1行。
struct StepRow: View {
    let step: PlanStep

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: step.kind.symbolName)
                .frame(width: 24)
                .foregroundColor(.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.kind.displayName)
                    .foregroundColor(.primary)
                Text(step.detailText)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
