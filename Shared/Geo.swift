import Foundation

struct GeoPoint: Codable, Hashable {
    var lat: Double
    var lon: Double

    static let earthRadiusKm = 6371.0088

    func distanceKm(to o: GeoPoint) -> Double {
        let p1 = lat * .pi / 180, p2 = o.lat * .pi / 180
        let dp = p2 - p1, dl = (o.lon - lon) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * Self.earthRadiusKm * asin(min(1, sqrt(a)))
    }

    func bearing(to o: GeoPoint) -> Double {
        let p1 = lat * .pi / 180, p2 = o.lat * .pi / 180
        let dl = (o.lon - lon) * .pi / 180
        let y = sin(dl) * cos(p2)
        let x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
        let b = atan2(y, x) * 180 / .pi
        return b < 0 ? b + 360 : b
    }

    /// Point reached after `km` along `bearing` degrees.
    func moved(km: Double, bearing: Double) -> GeoPoint {
        let d = km / Self.earthRadiusKm, b = bearing * .pi / 180
        let p1 = lat * .pi / 180, l1 = lon * .pi / 180
        let p2 = asin(sin(p1) * cos(d) + cos(p1) * sin(d) * cos(b))
        let l2 = l1 + atan2(sin(b) * sin(d) * cos(p1), cos(d) - sin(p1) * sin(p2))
        var lon2 = l2 * 180 / .pi
        if lon2 > 180 { lon2 -= 360 }
        if lon2 < -180 { lon2 += 360 }
        return GeoPoint(lat: p2 * 180 / .pi, lon: lon2)
    }

    static func compass(_ deg: Double) -> String {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let n = (deg.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return names[Int((n / 45).rounded()) % 8]
    }
}
