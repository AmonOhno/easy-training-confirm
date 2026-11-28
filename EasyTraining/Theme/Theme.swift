import SwiftUI

/// アプリの配色とスタイル。
///
/// 色はアセットカタログで「ライト / ダーク / コントラストを上げる」の4パターンを定義している。
/// どの組み合わせでも、本文の文字と背景のコントラスト比は WCAG AA（4.5:1）以上。
/// - アクセント（ブロンズ / シャンパンゴールド）と背景：4.7〜12.3
/// - 補助テキストと背景：6.1〜9.5
/// - アクセント上の文字（OnAccent）：5.3〜12.3
enum Theme {
    /// ブロンズ（ライト）/ シャンパンゴールド（ダーク）
    static let accent = Color("AccentColor")
    /// 温かみのあるオフホワイト（ライト）/ 墨色（ダーク）
    static let background = Color("AppBackground")
    /// カードや一覧の背景
    static let surface = Color("AppSurface")
    /// アクセント色の上に載せる文字
    static let onAccent = Color("OnAccent")
    static let textPrimary = Color("TextPrimary")
    /// 補助テキスト。システムの secondary は暖色の背景上でコントラストが足りないため独自に定義
    static let textSecondary = Color("TextSecondary")
}

extension View {
    /// 一覧画面に共通の背景を適用する。
    func themedList() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(Theme.background)
    }

    /// 一覧の行の背景を適用する。
    func themedRow() -> some View {
        listRowBackground(Theme.surface)
    }
}

/// 塗りつぶしの主ボタン。最小 64pt の高さで、手袋や走りながらでも押しやすくする。
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 64)
            .foregroundStyle(Theme.onAccent)
            .background(Theme.accent, in: .capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .contentShape(.capsule)
    }
}

/// 枠線だけの副ボタン。
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 64)
            .foregroundStyle(Theme.accent)
            .overlay(Capsule().strokeBorder(Theme.accent, lineWidth: 2))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.capsule)
    }
}
