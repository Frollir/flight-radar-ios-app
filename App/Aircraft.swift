import Foundation

struct Aircraft: Identifiable, Hashable {
    var hex: String
    var callsign: String?
    var registration: String?
    var typeCode: String?
    var typeName: String?
    var category: String?
    var position: GeoPoint
    var altitudeFt: Int?
    var onGround: Bool
    var speedKt: Double?
    var track: Double?
    var verticalFpm: Int?
    var squawk: String?
    /// Time of the last position report.
    var seenAt: Date

    var id: String { hex }
    var label: String { callsign ?? registration ?? hex.uppercased() }

    var emergency: String? {
        switch squawk {
        case "7500": return "Unlawful interference"
        case "7600": return "Radio failure"
        case "7700": return "General emergency"
        default: return nil
        }
    }

    var isHelicopter: Bool { category == "A7" }

    var phase: FlightPhase {
        if onGround { return .ground }
        let v = verticalFpm ?? 0
        if v > 400 { return .climbing }
        if v < -400 { return .descending }
        return .cruising
    }

    /// Dead-reckoned position. Stops after 60 s without a report.
    func predicted(at date: Date) -> GeoPoint {
        guard !onGround, let gs = speedKt, let trk = track else { return position }
        let dt = min(max(0, date.timeIntervalSince(seenAt)), 60)
        return position.moved(km: gs * 1.852 / 3600 * dt, bearing: trk)
    }
}

/// readsb-style JSON served by airplanes.live and adsb.lol.
struct ADSBResponse: Decodable {
    var ac: [Lossy]?

    /// Drops one bad record without failing the whole response.
    struct Lossy: Decodable {
        var value: RawAircraft?
        init(from decoder: Decoder) throws { value = try? RawAircraft(from: decoder) }
    }

    func aircraft(receivedAt now: Date) -> [Aircraft] {
        (ac ?? []).compactMap { $0.value?.model(now: now) }
    }
}

struct RawAircraft: Decodable {
    enum Altitude: Decodable {
        case ground, feet(Int)
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let d = try? c.decode(Double.self) { self = .feet(Int(d)) } else {
                guard try c.decode(String.self) == "ground" else {
                    throw DecodingError.dataCorruptedError(in: c, debugDescription: "altitude")
                }
                self = .ground
            }
        }
    }
    struct LastPosition: Decodable { var lat: Double?; var lon: Double?; var seen_pos: Double? }

    var hex: String
    var flight: String?
    var r: String?
    var t: String?
    var desc: String?
    var category: String?
    var lat: Double?
    var lon: Double?
    var lastPosition: LastPosition?
    var alt_baro: Altitude?
    var alt_geom: Double?
    var gs: Double?
    var track: Double?
    var true_heading: Double?
    var baro_rate: Double?
    var geom_rate: Double?
    var squawk: String?
    var seen_pos: Double?

    func model(now: Date) -> Aircraft? {
        guard let la = lat ?? lastPosition?.lat, let lo = lon ?? lastPosition?.lon,
              abs(la) <= 90, abs(lo) <= 180 else { return nil }
        let age = (lat != nil ? seen_pos : lastPosition?.seen_pos) ?? 0
        var ground = false
        var alt: Int?
        switch alt_baro {
        case .ground: ground = true; alt = 0
        case .feet(let f): alt = f
        case nil: alt = alt_geom.map { Int($0) }
        }
        func clean(_ s: String?) -> String? {
            let v = s?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (v ?? "").isEmpty ? nil : v
        }
        return Aircraft(
            hex: hex.lowercased(), callsign: clean(flight), registration: clean(r),
            typeCode: clean(t), typeName: clean(desc), category: category,
            position: GeoPoint(lat: la, lon: lo), altitudeFt: alt, onGround: ground,
            speedKt: gs, track: track ?? true_heading,
            verticalFpm: (baro_rate ?? geom_rate).map { Int($0) },
            squawk: squawk, seenAt: now.addingTimeInterval(-age))
    }
}
