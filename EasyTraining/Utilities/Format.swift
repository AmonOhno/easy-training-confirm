import Foundation

/// 表示用の書式。
enum Format {
    /// 計測中の時間表示（例：4:05、1:02:03）
    static func clock(_ seconds: TimeInterval) -> String {
        // ストップウォッチと同じく切り捨て（小数の誤差で 1 秒少なく見えないよう、わずかに足す）
        let total = max(0, Int((seconds + 0.001).rounded(.down)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    /// 計測中の距離表示（例：8.20 km、350 m）
    static func distance(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.2f km", meters / 1000)
        }
        return String(format: "%.0f m", max(0, meters))
    }

    /// メニュー用の短い距離表示（例：400 m、1 km、1.5 km）
    static func compactDistance(_ meters: Double) -> String {
        if meters < 1000 {
            return "\(Int(meters.rounded())) m"
        }
        let km = meters / 1000
        if km == km.rounded() {
            return "\(Int(km)) km"
        }
        return String(format: "%.1f km", km)
    }

    /// メニュー用の短い時間表示（例：90秒→1分30秒、600秒→10分）
    static func compactDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        var text = ""
        if h > 0 { text += "\(h)時間" }
        if m > 0 { text += "\(m)分" }
        if s > 0 || text.isEmpty { text += "\(s)秒" }
        return text
    }

    /// ペース表示（例：4'30"）。不正値は --'--"
    static func pace(_ secondsPerKm: Double) -> String {
        guard secondsPerKm.isFinite, secondsPerKm > 0 else { return "--'--\"" }
        let total = Int(secondsPerKm.rounded())
        return String(format: "%d'%02d\"", total / 60, total % 60)
    }

    /// ペース範囲（例：4'20"–4'40"/km）
    static func paceRange(_ target: PaceTarget) -> String {
        "\(pace(target.fastestSecondsPerKm))–\(pace(target.slowestSecondsPerKm))/km"
    }
}
