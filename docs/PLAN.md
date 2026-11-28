# 開発方針

## コンセプト

**「押すだけ・聞くだけ」で記録が残るトレーニングマネージャー**

- ランニング：▶️ と ⏹ を押すだけ。走行とレストは自動で分ける
- メニュー：ランニングも筋トレも事前にメニューを作り、当日は音声に従うだけ

## 前提

| 項目 | 方針 |
|---|---|
| 対象 OS | **iOS 14.0 以降**（iPhone のみ） |
| Apple Watch | 今回は対応しない（今後の機能追加で対応） |
| 先に作る機能 | **ランニング** → 筋トレ |
| UI | SwiftUI（iOS 14 で使える API に限る） |
| プロジェクト管理 | XcodeGen（`project.yml` から `.xcodeproj` を生成） |

### iOS 14 対応で気をつけること

Xcode 26 が公式にサポートする最小デプロイターゲットは iOS 15 です。iOS 14 対象でもビルドや実機での動作確認はできますが、App Store への提出が通るかは不確実です。
iOS 14 が動く iPhone はすべて iOS 15 に更新できるので、**公開前に最小 OS を iOS 15 へ上げる**ことも選択肢に入れておきます（iOS 14 で使える API だけで書いていれば、コードの修正は不要）。

| 使いたい機能 | 必要な OS | iOS 14 での代わり |
|---|---|---|
| SwiftData | 17 | Codable + JSON ファイル（必要になったら Core Data） |
| NavigationStack | 16 | NavigationView |
| iPhone 単体の HKWorkoutSession | 17 | ラン終了後に HKWorkoutBuilder で HealthKit に保存 |
| Swift Charts | 16 | 自作のグラフ、または後回し |
| SwiftUI Map の軌跡表示 | 17 | MKMapView を UIViewRepresentable で包む |
| Live Activity | 16.1 | `if #available` で対応 OS のみ有効化 |
| App Intents（Siri、アクションボタン） | 16 | `if #available` で対応 OS のみ有効化 |
| `.task`、`dismiss` など | 15 | `onAppear`、`presentationMode` |

## 使用するフレームワーク

| 目的 | フレームワーク |
|---|---|
| 距離・ペース・ルート | CoreLocation |
| 停止（レスト）の検知、ケイデンス | CoreMotion（CMMotionActivityManager / CMPedometer） |
| 音声案内 | AVSpeechSynthesizer + AVAudioSession（`.duckOthers` で音楽の音量を一時的に下げる） |
| ヘルスケア連携 | HealthKit |

## 機能

### 🏃 ランニング

#### フリーラン
- 開始・一時停止・終了の3ボタンだけ
- 時間・距離・平均ペース・ルート
- **レストの自動検知**：GPS の速度と CoreMotion の活動種別を組み合わせる。例えば「速度 1.0 m/s 未満が5秒続いたらレスト開始」とし、走行とレストを区間として記録
- 1km ごとの音声ラップ

#### メニューラン
メニューは「ステップ」を並べて作り、繰り返したい部分はブロックにまとめる。

```
ウォームアップ   ジョグ 10分
┌ 繰り返し ×5 ─────────────┐
│ 走る   1km  目標ペース 4:30/km
│ レスト 90秒（ジョグ or 静止）
└──────────────────────┘
クールダウン     ジョグ 5分
```

- ステップの種類：ウォームアップ、走る、レスト、クールダウン
- 終わる条件：距離、時間、手動
- 目標ペースの範囲（心拍ゾーンは後の段階で対応）
- テンプレート：1km×5、400m×8、ペース走、ビルドアップ走、LSD

音声案内：
- ステップの開始：「2本目、1キロ。目標ペース4分30秒」
- 走行中：「残り200メートル」「ペースが速いです」（目標の範囲から外れたときだけ）
- レスト：「レスト90秒」→「残り10秒」→「3、2、1、スタート」
- 終了：「メニュー完了。合計8.2キロ、42分」

レストの扱い：
- 予定のレスト：メニューで決めた秒数をカウントダウンする
- 予定外の停止（信号待ちなど）：自動で一時停止し、走行時間に含めない
- 記録には予定値と実績値の両方を残す

### 💪 筋トレ（ランニングの後に作る）
- メニュー：種目 → セット数・回数・重量・レスト時間
- 実行モード：音声で進行し、セットが終わったらタップかイヤホン操作で次へ。レストのカウントダウンを読み上げる
- 実績を自動で保存する

## 設計

```
TrainingPlan ─< PlanItem ( step | repeatBlock(count) ─< PlanStep )
PlanStep:
  kind       : warmup / run / rest / cooldown（筋トレ用の種類を後で追加）
  end        : distance / time / manual
  paceTarget : 目標ペースの範囲（任意）
  restStyle  : jog / stand（レストのみ）

RunSession ─< RunSegment(type: run/rest, origin: planned/autoDetected/manual,
                          予定の終了条件, 実績の時間・距離)
```

- `RunTracker`：CoreLocation と CoreMotion から距離・時間・ペースを計算し、停止を検知する
- `GuidedSessionEngine`（ランニングと筋トレで共通）：展開済みのステップ（`TrainingPlan.flattenedSteps()`）を順に進め、音声案内とカウントダウンを受け持つ
  - ランニング：距離・時間の条件に達したら自動で次へ
  - 筋トレ：タップやイヤホン操作で次へ
- `TrainingStore`：保存の窓口。画面はここの API だけを使うので、保存方式を後から置き換えやすい

## 進め方

1. ✅ **Step 1**：プロジェクトの雛形、データモデル、メニューの作成・編集画面、テンプレート
2. **Step 2**：フリーランの計測（RunTracker、計測画面、記録の保存）
3. **Step 3**：レストの自動検知、音声ラップ
4. **Step 4**：`GuidedSessionEngine` とメニューラン
5. **Step 5**：筋トレのメニュー（同じエンジンを使う）
6. **Step 6**：履歴の詳細（ルート地図、区間ごとの表示）、HealthKit 連携
7. **Step 7**：Live Activity、App Intents（iOS 16 以降のみ）
8. 将来：Apple Watch 対応

## リスク

- **バックグラウンドでの計測**：Background Location が必須。電池消費を抑えるため `activityType = .fitness` を指定し、精度を調整する
- **レスト判定の誤検知**：しきい値を設定で変えられるようにし、手動の一時停止も残す
- **実機での確認が必要**：GPS とモーションはシミュレータでは十分に確認できない
