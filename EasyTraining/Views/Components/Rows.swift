import SwiftUI

/// メニュー一覧の1行。
struct PlanRow: View {
    let plan: TrainingPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(plan.name)
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text(plan.summaryText)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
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
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.kind.displayName)
                    .foregroundStyle(Theme.textPrimary)
                Text(step.detailText)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.vertical, 2)
    }
}
