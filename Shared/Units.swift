import Foundation

enum UnitSystem: String, Codable, CaseIterable, Hashable {
    case aviation, metric

    var title: String { self == .aviation ? "ft, kt, nm" : "m, km/h, km" }

    private func grouped(_ v: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: v)) ?? String(Int(v))
    }

    func altitude(_ ft: Int?) -> String {
        guard let ft = ft else { return "–" }
        return self == .aviation ? grouped(Double(ft)) + " ft" : grouped(Double(ft) * 0.3048) + " m"
    }

    func speed(_ kt: Double?) -> String {
        guard let kt = kt else { return "–" }
        return self == .aviation ? grouped(kt) + " kt" : grouped(kt * 1.852) + " km/h"
    }

    func distance(_ km: Double?) -> String {
        guard let km = km else { return "–" }
        return self == .aviation ? grouped(km / 1.852) + " nm" : grouped(km) + " km"
    }

    func climb(_ fpm: Int?) -> String {
        guard let fpm = fpm else { return "–" }
        let sign = fpm > 0 ? "+" : ""
        return self == .aviation
            ? sign + grouped(Double(fpm)) + " ft/min"
            : sign + String(format: "%.1f m/s", Double(fpm) * 0.00508)
    }
}
