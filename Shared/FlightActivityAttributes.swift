import ActivityKit
import Foundation

struct FlightActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phase: FlightPhase
        var hex: String?
        var aircraft: String?
        var originCode: String?
        var originCity: String?
        var destCode: String?
        var destCity: String?
        var altitudeFt: Int?
        var speedKt: Double?
        var heading: Double?
        var remainingKm: Double?
        /// 0...1 along the route at `updatedAt`.
        var progress: Double?
        var eta: Date?
        var updatedAt: Date
        var units: UnitSystem

        /// Start date that makes a timer-driven bar show `progress` now and finish at `eta`.
        /// The bar then moves by itself while the app is suspended.
        var barInterval: ClosedRange<Date>? {
            guard let eta = eta, let p = progress, p < 0.999 else { return nil }
            let left = eta.timeIntervalSince(updatedAt)
            guard left > 1 else { return nil }
            return eta.addingTimeInterval(-left / (1 - max(0, p)))...eta
        }
    }

    var trackID: String
    var title: String
}
