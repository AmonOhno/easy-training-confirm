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

    private let original: PlanStep
    private let onSave: (PlanStep) -> Void

    init(step: PlanStep, onSave: @escaping (PlanStep) -> Void) {
        original = step
        self.onSave = onSave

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
                        ForEach(StepKind.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("終わる条件") {
                    Picker("終わる条件", selection: $endType) {
                        ForEach(StepEndType.allCases) { Text($0.displayName).tag($0) }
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
                        Text("ボタンかイヤホンの操作で次のステップに進みます")
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                if kind == .rest {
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
                        Text("範囲から外れたときだけ音声で知らせます。")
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
            .navigationTitle("ステップ")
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
        if kind == .rest {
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
