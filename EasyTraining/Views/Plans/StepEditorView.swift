import SwiftUI

/// 1ステップの編集画面。
struct StepEditorView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var kind: StepKind
    @State private var endType: StepEndType
    // 距離は「km」と「100m単位」、時間は「分」と「5秒単位」に分けて入力する
    @State private var kilometers: Int
    @State private var extraMeters: Int
    @State private var minutes: Int
    @State private var seconds: Int
    @State private var usesPaceTarget: Bool
    @State private var fastestPace: Double
    @State private var slowestPace: Double
    @State private var restStyle: RestStyle
    // 筋トレの種目
    @State private var exerciseName: String
    @State private var reps: Int
    @State private var weightKg: Double

    private let original: PlanStep
    private let planKind: PlanKind
    private let onSave: (PlanStep) -> Void

    init(step: PlanStep, planKind: PlanKind = .run, onSave: @escaping (PlanStep) -> Void) {
        original = step
        self.planKind = planKind
        self.onSave = onSave
        _exerciseName = State(initialValue: step.exerciseName ?? "")
        _reps = State(initialValue: step.reps ?? 10)
        _weightKg = State(initialValue: step.weightKg ?? 0)

        _kind = State(initialValue: step.kind)
        _endType = State(initialValue: step.end.type)

        var distance = 1000
        var time = 300
        switch step.end {
        case .distance(let meters): distance = Int(meters.rounded())
        case .time(let value): time = Int(value.rounded())
        case .manual: break
        }
        _kilometers = State(initialValue: distance / 1000)
        _extraMeters = State(initialValue: distance % 1000)
        _minutes = State(initialValue: time / 60)
        _seconds = State(initialValue: time % 60)

        _usesPaceTarget = State(initialValue: step.paceTarget != nil)
        _fastestPace = State(initialValue: step.paceTarget?.fastestSecondsPerKm ?? 300)
        _slowestPace = State(initialValue: step.paceTarget?.slowestSecondsPerKm ?? 330)
        _restStyle = State(initialValue: step.restStyle ?? .jog)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("種類") {
                    Picker("種類", selection: $kind) {
                        ForEach(planKind.stepKinds) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                if kind == .exercise {
                    Section {
                        TextField("種目名（例：ベンチプレス）", text: $exerciseName)
                        Stepper("重量：\(weightLabel)", value: $weightKg, in: 0...300, step: 2.5)
                    } header: {
                        Text("種目")
                    } footer: {
                        Text("重量を 0 にすると「自重」になります。")
                    }
                }

                Section(kind == .exercise ? "やり方" : "終わる条件") {
                    Picker("終わる条件", selection: $endType) {
                        ForEach(endTypeOptions) { Text(endTypeLabel($0)).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    switch endType {
                    case .distance:
                        Stepper("km：\(kilometers)", value: $kilometers, in: 0...100)
                        Stepper("m：\(extraMeters)", value: $extraMeters, in: 0...900, step: 100)
                        LabeledContent("合計", value: Format.compactDistance(totalMeters))
                    case .time:
                        Stepper("分：\(minutes)", value: $minutes, in: 0...240)
                        Stepper("秒：\(seconds)", value: $seconds, in: 0...55, step: 5)
                        LabeledContent("合計", value: Format.compactDuration(totalSeconds))
                    case .manual:
                        if kind == .exercise {
                            Stepper("回数：\(reps)回", value: $reps, in: 1...100)
                            Text("セットが終わったら、ボタンかイヤホンの1回押しで次へ進みます")
                                .foregroundStyle(Theme.textSecondary)
                        } else {
                            Text("ボタンかイヤホンの操作で次のステップに進みます")
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }

                if kind == .exercise || planKind == .strength {
                    // 筋トレでは、レストの過ごし方と目標ペースは使わない
                    EmptyView()
                } else if kind == .rest {
                    Section("レストの過ごし方") {
                        Picker("レストの過ごし方", selection: $restStyle) {
                            ForEach(RestStyle.allCases) { Text($0.displayName).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                } else {
                    Section {
                        Toggle("目標ペースを設定", isOn: $usesPaceTarget)
                        if usesPaceTarget {
                            Stepper(
                                "速いほう：\(Format.pace(fastestPace))/km",
                                value: $fastestPace, in: 120...900, step: 5
                            )
                            Stepper(
                                "遅いほう：\(Format.pace(slowestPace))/km",
                                value: $slowestPace, in: 120...900, step: 5
                            )
                        }
                    } header: {
                        Text("目標ペース")
                    } footer: {
                        Text("今の走り方を続けると目標（遅いほうのペースで走りきったときのタイム）に届かない見込みのときだけ、音声で知らせます。走り出しの遅れや、一瞬のペースの上下では知らせません。")
                    }
                }
            }
            .monospacedDigit()
            .themedList()
            // 「速いほう ≦ 遅いほう」を保つ
            .onChange(of: fastestPace) { _, newValue in
                if slowestPace < newValue { slowestPace = newValue }
            }
            .onChange(of: slowestPace) { _, newValue in
                if fastestPace > newValue { fastestPace = newValue }
            }
            .onChange(of: kind) { _, _ in
                // 種類を変えて、その種類で使えない終わり方になったら直す
                if !endTypeOptions.contains(endType) { endType = endTypeOptions[0] }
            }
            .navigationTitle(kind == .exercise ? "種目" : "ステップ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") {
                        onSave(makeStep())
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
    }

    // MARK: 入力値

    private var totalMeters: Double { Double(kilometers * 1000 + extraMeters) }
    private var totalSeconds: Double { Double(minutes * 60 + seconds) }

    /// 重量の表示（例：60kg、62.5kg、自重）
    private var weightLabel: String {
        PlanStep(kind: .exercise, end: .manual, weightKg: weightKg).weightText
    }

    /// 選べる終わり方（筋トレの種目は「回数」か「時間」、筋トレのレストは「時間」か「手動」）
    private var endTypeOptions: [StepEndType] {
        if kind == .exercise { return [.manual, .time] }
        if planKind == .strength { return [.time, .manual] }
        return StepEndType.allCases
    }

    private func endTypeLabel(_ type: StepEndType) -> String {
        kind == .exercise && type == .manual ? "回数" : type.displayName
    }

    private var isValid: Bool {
        switch endType {
        case .distance: return totalMeters > 0
        case .time: return totalSeconds > 0
        case .manual: return true
        }
    }

    private func makeStep() -> PlanStep {
        var step = original
        step.kind = kind
        switch endType {
        case .distance: step.end = .distance(meters: totalMeters)
        case .time: step.end = .time(seconds: totalSeconds)
        case .manual: step.end = .manual
        }
        if kind == .exercise {
            let name = exerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
            step.exerciseName = name.isEmpty ? nil : name
            step.reps = endType == .manual ? reps : nil
            step.weightKg = weightKg > 0 ? weightKg : nil
            step.paceTarget = nil
            step.restStyle = nil
            return step
        }
        step.exerciseName = nil
        step.reps = nil
        step.weightKg = nil
        if planKind == .strength {
            step.paceTarget = nil
            step.restStyle = nil
        } else if kind == .rest {
            step.paceTarget = nil
            step.restStyle = restStyle
        } else {
            step.paceTarget = usesPaceTarget
                ? PaceTarget(fastestSecondsPerKm: fastestPace, slowestSecondsPerKm: slowestPace)
                : nil
            step.restStyle = nil
        }
        return step
    }
}
