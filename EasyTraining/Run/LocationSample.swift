import Foundation

/// 計測に使う位置情報の1点。CoreLocation に依存しない形にしておき、テストで扱いやすくする。
struct LocationSample: Equatable, Sendable {
    var timestamp: Date
    var latitude: Double
    var longitude: Double
    /// 水平方向の誤差（m）。負の値は無効
    var horizontalAccuracy: Double
    /// 速度（m/s）。負の値は不明
    var speed: Double

    /// 2点間の距離（m）。ハバーサイン公式。
    func distance(to other: LocationSample) -> Double {
        let earthRadius = 6_371_000.0
        let lat1 = latitude * .pi / 180
        let lat2 = other.latitude * .pi / 180
        let dLat = (other.latitude - latitude) * .pi / 180
        let dLon = (other.longitude - longitude) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return earthRadius * 2 * atan2(sqrt(a), sqrt(1 - a))
    }
}
