import SwiftUI

/// 1ステップの編集画面。
struct StepEditorView: View {
    @Environment(\.presentationMode) private var presentationMode

    @State private var kind: StepKind
    @State private var endType: StepEndType
    @State private var distanceMeters: Double
    @State private var timeSeconds: Double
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

        var distance = 1000.0
        var time = 300.0
        switch step.end {
        case .distance(let meters): distance = meters
        case .time(let seconds): time = seconds
        case .manual: break
        }
        _distanceMeters = State(initialValue: distance)
        _timeSeconds = State(initialValue: time)

        _usesPaceTarget = State(initialValue: step.paceTarget != nil)
        _fastestPace = State(initialValue: step.paceTarget?.fastestSecondsPerKm ?? 300)
        _slowestPace = State(initialValue: step.paceTarget?.slowestSecondsPerKm ?? 330)
        _restStyle = State(initialValue: step.restStyle ?? .jog)
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("種類")) {
                    Picker("種類", selection: $kind) {
                        ForEach(StepKind.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(SegmentedPickerStyle())
                }

                Section(header: Text("終わる条件")) {
                    Picker("終わる条件", selection: $endType) {
                        ForEach(StepEndType.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(SegmentedPickerStyle())

                    switch endType {
                    case .distance:
                        Stepper(value: kilometersBinding, in: 0...100) {
                            Text("km：\(Int(distanceMeters) / 1000)")
                        }
                        Stepper(value: hundredMetersBinding, in: 0...900, step: 100) {
                            Text("m：\(Int(distanceMeters) % 1000)")
                        }
                        Text("合計 \(Format.compactDistance(distanceMeters))")
                            .foregroundColor(.secondary)
                    case .time:
                        Stepper(value: minutesBinding, in: 0...240) {
                            Text("分：\(Int(timeSeconds) / 60)")
                        }
                        Stepper(value: secondsBinding, in: 0...55, step: 5) {
                            Text("秒：\(Int(timeSeconds) % 60)")
                        }
                        Text("合計 \(Format.compactDuration(timeSeconds))")
                            .foregroundColor(.secondary)
                    case .manual:
                        Text("ボタンかイヤホンの操作で次のステップに進みます")
                            .foregroundColor(.secondary)
                    }
                }

                if kind == .rest {
                    Section(header: Text("レストの過ごし方")) {
                        Picker("レストの過ごし方", selection: $restStyle) {
                            ForEach(RestStyle.allCases) { Text($0.displayName).tag($0) }
                        }
                        .pickerStyle(SegmentedPickerStyle())
                    }
                } else {
                    Section(
                        header: Text("目標ペース"),
                        footer: Text("範囲から外れたときだけ音声で知らせます。")
                    ) {
                        Toggle("目標ペースを設定", isOn: $usesPaceTarget)
                        if usesPaceTarget {
                            Stepper(value: fastestBinding, in: 120...900, step: 5) {
                                Text("速いほう：\(Format.pace(fastestPace))/km")
                            }
                            Stepper(value: slowestBinding, in: 120...900, step: 5) {
                                Text("遅いほう：\(Format.pace(slowestPace))/km")
                            }
                        }
                    }
                }
            }
            .navigationTitle("ステップ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", action: close)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") {
                        onSave(makeStep())
                        close()
                    }
                    .disabled(!isValid)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    // MARK: 入力値

    private var isValid: Bool {
        switch endType {
        case .distance: return distanceMeters > 0
        case .time: return timeSeconds > 0
        case .manual: return true
        }
    }

    private func makeStep() -> PlanStep {
        var step = original
        step.kind = kind
        switch endType {
        case .distance: step.end = .distance(meters: distanceMeters)
        case .time: step.end = .time(seconds: timeSeconds)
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

    // 距離は「km」と「100m単位」、時間は「分」と「5秒単位」の2つの Stepper で入力する
    private var kilometersBinding: Binding<Int> {
        Binding(
            get: { Int(distanceMeters) / 1000 },
            set: { distanceMeters = Double($0 * 1000 + Int(distanceMeters) % 1000) }
        )
    }

    private var hundredMetersBinding: Binding<Int> {
        Binding(
            get: { Int(distanceMeters) % 1000 },
            set: { distanceMeters = Double((Int(distanceMeters) / 1000) * 1000 + $0) }
        )
    }

    private var minutesBinding: Binding<Int> {
        Binding(
            get: { Int(timeSeconds) / 60 },
            set: { timeSeconds = Double($0 * 60 + Int(timeSeconds) % 60) }
        )
    }

    private var secondsBinding: Binding<Int> {
        Binding(
            get: { Int(timeSeconds) % 60 },
            set: { timeSeconds = Double((Int(timeSeconds) / 60) * 60 + $0) }
        )
    }

    // 「速いほう ≦ 遅いほう」を保つ
    private var fastestBinding: Binding<Double> {
        Binding(
            get: { fastestPace },
            set: { value in
                fastestPace = value
                if slowestPace < value { slowestPace = value }
            }
        )
    }

    private var slowestBinding: Binding<Double> {
        Binding(
            get: { slowestPace },
            set: { value in
                slowestPace = value
                if fastestPace > value { fastestPace = value }
            }
        )
    }

    private func close() {
        presentationMode.wrappedValue.dismiss()
    }
}
