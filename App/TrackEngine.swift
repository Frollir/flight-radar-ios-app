import Foundation

/// A flight the user follows. `hex` is empty until the aircraft transmits.
struct TrackedFlight: Codable, Identifiable, Hashable {
    var id: String
    var title: String
    var callsign: String?
    var hex: String?
    var aircraft: String?
    var route: FlightRoute?
    var phase: FlightPhase = .waiting
    var hasFlown = false
    var lastSeen: Date?
    var lastPosition: GeoPoint?
    var altitudeFt: Int?
    var speedKt: Double?
    var heading: Double?
    var progress: Double?
    var remainingKm: Double?
    var eta: Date?
    var sentArrivalAlert = false
    var sentLostAlert = false
    var emergencySquawk: String?
    var addedAt = Date()
}

enum FlightEvent: Equatable {
    case signalFound, tookOff, arrivingSoon(minutes: Int), landed, probablyLanded, signalLost
    case emergency(String)
}

/// Pure state machine: one poll result in, new state and events out.
enum TrackEngine {
    static let lostAfter: TimeInterval = 10 * 60
    static let arrivalWindow: TimeInterval = 30 * 60

    static func step(_ old: TrackedFlight, with seen: Aircraft?, now: Date) -> (TrackedFlight, [FlightEvent]) {
        var f = old
        var events: [FlightEvent] = []

        // A report older than the limit is the same as no report.
        guard let a = seen, now.timeIntervalSince(a.seenAt) < lostAfter else {
            guard let last = f.lastSeen, f.phase != .landed,
                  now.timeIntervalSince(last) >= lostAfter else { return (f, []) }
            let nearDest = f.route.flatMap { r in f.lastPosition.map { $0.distanceKm(to: r.destination.position) < 40 } } ?? false
            if f.hasFlown, nearDest, (f.altitudeFt ?? .max) < 5000 {
                f.phase = .landed
                f.eta = nil; f.progress = 1; f.remainingKm = 0
                return (f, [.probablyLanded])
            }
            f.phase = f.hasFlown ? .lost : .waiting
            if f.hasFlown, !f.sentLostAlert {
                f.sentLostAlert = true
                events.append(.signalLost)
            }
            return (f, events)
        }

        if old.phase == .waiting { events.append(.signalFound) }
        f.hex = a.hex
        f.callsign = f.callsign ?? a.callsign
        f.aircraft = a.typeName ?? a.typeCode ?? f.aircraft
        f.lastSeen = a.seenAt
        f.lastPosition = a.position
        f.altitudeFt = a.altitudeFt
        f.speedKt = a.speedKt
        f.heading = a.track
        f.sentLostAlert = false
        f.phase = a.phase

        if a.onGround {
            if old.hasFlown {
                f.phase = .landed
                if old.phase != .landed { events.append(.landed) }
            }
        } else {
            if old.phase == .ground { events.append(.tookOff) }
            f.hasFlown = true
        }

        // Wrong route data or a diversion. Do not name an airport that the aircraft does not use.
        if let r = f.route, !r.fits(a) { f.route = nil }
        if let r = f.route {
            let e = r.estimate(for: a, now: now)
            f.progress = e.progress
            f.remainingKm = e.remainingKm
            f.eta = e.eta
            if f.phase.isAirborne, !f.sentArrivalAlert, let eta = e.eta {
                let left = eta.timeIntervalSince(now)
                if left <= arrivalWindow {
                    f.sentArrivalAlert = true
                    events.append(.arrivingSoon(minutes: max(1, Int((left / 60).rounded()))))
                }
            }
        } else {
            f.progress = nil; f.remainingKm = nil; f.eta = nil
        }
        if f.phase == .landed { f.eta = nil; f.progress = f.route == nil ? nil : 1; f.remainingKm = nil }

        if let text = a.emergency {
            if f.emergencySquawk != a.squawk { events.append(.emergency("Squawk \(a.squawk ?? ""): \(text)")) }
            f.emergencySquawk = a.squawk
        } else {
            f.emergencySquawk = nil
        }
        return (f, events)
    }
}

/// Decides which nearby aircraft deserve an alert. One alert for each aircraft in 45 minutes.
struct NearbyFilter {
    private var alerted: [String: Date] = [:]
    static let quiet: TimeInterval = 45 * 60

    mutating func pick(_ list: [Aircraft], around me: GeoPoint, radiusKm: Double, maxAltFt: Int, now: Date) -> [(Aircraft, Double)] {
        alerted = alerted.filter { now.timeIntervalSince($0.value) < Self.quiet }
        let hits = list
            .filter { !$0.onGround && ($0.altitudeFt ?? .max) <= maxAltFt && alerted[$0.hex] == nil }
            .map { ($0, $0.position.distanceKm(to: me)) }
            .filter { $0.1 <= radiusKm }
            .sorted { $0.1 < $1.1 }
            .prefix(3)
        for h in hits { alerted[h.0.hex] = now }
        return Array(hits)
    }
}
