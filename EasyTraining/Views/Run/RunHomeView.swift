import SwiftData
import SwiftUI

/// ランタブのトップ。フリーランの開始と、音声案内・イヤホン操作の設定。
struct RunHomeView: View {
    @Environment(RunTracker.self) private var tracker
    @Query(sort: \StoredPlan.sortOrder) private var plans: [StoredPlan]
    @State private var showsMenuRunNotReady = false

    private var startFooter: String {
        if tracker.isEarphoneControlActive {
            return "イヤホンのボタンを1回押しても開始できます。走行とレストは自動で分けて記録します。"
        }
        if tracker.earphoneControlEnabled {
            return "音楽の再生中は音楽を優先するため、イヤホンのボタンは音楽の操作になります。走行とレストは自動で分けて記録します。"
        }
        return "走行とレストは自動で分けて記録します。"
    }

    var body: some View {
        @Bindable var tracker = tracker

        NavigationStack {
            List {
                Section {
                    Button("フリーランを開始", systemImage: "play.fill") {
                        tracker.start()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
                    .listRowBackground(Color.clear)
                    .accessibilityHint("時間・距離・ペースの計測を始めます")
                } footer: {
                    Text(startFooter)
                        .foregroundStyle(Theme.textSecondary)
                }

                Section {
                    Toggle("イヤホンのボタンで操作", isOn: $tracker.earphoneControlEnabled)
                    if tracker.earphoneControlEnabled {
                        LabeledContent("1回押し", value: "開始・一時停止・再開")
                        LabeledContent("2回押し", value: "現在の状況を読み上げ")
                        LabeledContent("3回押し", value: "終了（一時停止中のみ）")
                    }
                } header: {
                    Text("イヤホン操作")
                } footer: {
                    Text("音楽を再生していないときは、アプリを開いている間とラン中に、イヤホンのボタンでこのアプリを操作できます。\n音楽を再生中は音楽を優先するため、イヤホンのボタンは音楽の操作になります（iOS の仕様で、どちらか一方しか受け取れません）。そのときは画面のボタンで操作してください。音声案内は、音楽の音量を一時的に下げて流れます。")
                        .foregroundStyle(Theme.textSecondary)
                }

                Section {
                    Picker("距離の読み上げ", selection: $tracker.distanceAnnouncementMeters) {
                        Text("オフ").tag(0.0)
                        Text("500 m ごと").tag(500.0)
                        Text("1 km ごと").tag(1000.0)
                        Text("2 km ごと").tag(2000.0)
                    }
                    Picker("時間の読み上げ", selection: $tracker.timeAnnouncementSeconds) {
                        Text("オフ").tag(0.0)
                        Text("5分ごと").tag(300.0)
                        Text("10分ごと").tag(600.0)
                        Text("15分ごと").tag(900.0)
                    }
                    Button("音声案内をテスト", systemImage: "speaker.wave.2") {
                        tracker.testAnnouncement()
                    }
                    .accessibilityHint("距離と時間の読み上げの例を再生します")
                } header: {
                    Text("音声案内")
                } footer: {
                    Text("開始・一時停止・再開・レスト・終了の合図は、常に読み上げます。音楽の再生中は、読み上げのときだけ音楽の音量を下げます。VoiceOver を使っている場合は、VoiceOver の声と速さで読み上げます。")
                        .foregroundStyle(Theme.textSecondary)
                }

                Section {
                    if plans.isEmpty {
                        Text("メニュータブでメニューを作成してください")
                            .foregroundStyle(Theme.textSecondary)
                    }
                    ForEach(plans) { stored in
                        Button {
                            showsMenuRunNotReady = true
                        } label: {
                            HStack {
                                PlanRow(plan: stored.plan)
                                Spacer()
                                Image(systemName: "play.fill")
                                    .foregroundStyle(Theme.accent)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                } header: {
                    Text("メニューラン")
                } footer: {
                    Text("選んだメニューを音声案内に従って進めます（Step 4 で対応予定）。")
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .listStyle(.insetGrouped)
            .themedList()
            .navigationTitle("ラン")
            .onAppear { tracker.prepareLocation() }
            .alert("準備中", isPresented: $showsMenuRunNotReady) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("メニューランは Step 4 で実装します。")
            }
        }
    }
}
