# かんたんトレーニング（EasyTraining）

ランニングと筋トレの記録を「押すだけ・聞くだけ」にする iPhone アプリ。
開発方針は [docs/PLAN.md](docs/PLAN.md) を参照。

- 対象：iOS 18.0 以降（iPhone）
- 構成：SwiftUI、SwiftData、Swift 6、Swift Testing

## セットアップ（Mac）

1. Xcode をインストールする
2. XcodeGen をインストールする
   ```sh
   brew install xcodegen
   ```
3. プロジェクトを生成して開く
   ```sh
   xcodegen generate
   open EasyTraining.xcodeproj
   ```
4. 実機で動かす場合は、ターゲット EasyTraining の Signing & Capabilities で自分の Team を選ぶ
   （必要に応じて `project.yml` の `bundleIdPrefix` と `PRODUCT_BUNDLE_IDENTIFIER` を自分用に変更する）

`.xcodeproj` は生成物なのでリポジトリには含めません。ファイルを追加・削除したら `xcodegen generate` を実行し直してください。

## テスト

Xcode で `⌘U`、またはコマンドラインで実行する。

```sh
xcodebuild test -scheme EasyTraining -destination 'platform=iOS Simulator,name=iPhone 17'
# シミュレータ名は `xcrun simctl list devices` で確認できます
```

## ディレクトリ構成

```
EasyTraining/
  App/          アプリのエントリポイント
  Models/       メニュー（TrainingPlan）とラン記録（RunSession）、テンプレート
  Run/          ランの計測（RunRecorder・RestDetector・RunTracker）と音声案内の文言
  Services/     音声の読み上げ（VoiceAnnouncer）とイヤホン操作（RemoteCommandController）
  Theme/        配色とボタンのスタイル
  Storage/      保存（SwiftData のモデル、テンプレートの初期投入）
  Utilities/    表示用の書式
  Views/        画面（ラン、メニュー、履歴）
EasyTrainingTests/  単体テスト
docs/PLAN.md    開発方針
project.yml     XcodeGen の設定
```

## 実機での確認ポイント

GPS・音声・イヤホン操作はシミュレータでは十分に確かめられないため、実機で確認する。

- 画面をロックしてポケットに入れても、時間・距離の計測と音声案内が続くか
- イヤホンのボタン（1回・2回・3回押し）で、開始・一時停止・状況の読み上げ・終了ができるか
- イヤホン操作をオフにしたとき、音楽を流しながら音声案内が聞こえるか（音量が一時的に下がるか）
- 信号待ちなどで止まったとき、レストの合図が出るか
