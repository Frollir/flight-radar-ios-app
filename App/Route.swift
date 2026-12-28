import Foundation

struct Airport: Codable, Hashable {
    var iata: String
    var icao: String
    var name: String
    var city: String
    var position: GeoPoint
    var code: String { iata.isEmpty ? icao : iata }
}

struct FlightRoute: Codable, Hashable {
    var callsign: String
    var callsignIATA: String?
    var airline: String?
    var origin: Airport
    var destination: Airport

    var lengthKm: Double { origin.position.distanceKm(to: destination.position) }

    /// Route databases can be out of date. Reject a route when the aircraft is far off it.
    func fits(_ a: Aircraft) -> Bool {
        // Below 10,000 ft an aircraft is near an airport. It must be one of these two.
        let nearest = min(a.position.distanceKm(to: origin.position), a.position.distanceKm(to: destination.position))
        if a.onGround || (a.altitudeFt ?? .max) < 10000, nearest > 150 { return false }
        let via = a.position.distanceKm(to: origin.position) + a.position.distanceKm(to: destination.position)
        return via <= lengthKm * 1.3 + 150
    }

    struct Estimate: Equatable {
        var progress: Double
        var remainingKm: Double
        var eta: Date?
    }

    func estimate(for a: Aircraft, now: Date) -> Estimate {
        let left = a.position.distanceKm(to: destination.position)
        let done = a.position.distanceKm(to: origin.position)
        let p = done + left > 0 ? done / (done + left) : 0
        guard !a.onGround, let gs = a.speedKt, gs > 40 else {
            return Estimate(progress: p, remainingKm: left, eta: nil)
        }
        // While climbing, assume the aircraft will speed up. Add time for approach.
        let kt = a.phase == .climbing && left > 300 ? max(gs, 420) : gs
        let approach = left > 60 ? 8 * 60.0 : 2 * 60.0
        return Estimate(progress: p, remainingKm: left,
                        eta: now.addingTimeInterval(left / (kt * 1.852) * 3600 + approach))
    }
}

/// adsbdb.com route response.
struct RouteResponse: Decodable {
    struct Body: Decodable { var flightroute: Raw? }
    struct Raw: Decodable {
        var callsign: String
        var callsign_iata: String?
        var callsign_icao: String?
        var airline: Airline?
        var origin: Port
        var destination: Port
    }
    struct Airline: Decodable { var name: String? }
    struct Port: Decodable {
        var iata_code: String?
        var icao_code: String?
        var name: String?
        var municipality: String?
        var latitude: Double
        var longitude: Double
        var model: Airport {
            Airport(iata: iata_code ?? "", icao: icao_code ?? "", name: name ?? "",
                    city: municipality ?? "", position: GeoPoint(lat: latitude, lon: longitude))
        }
    }
    var response: Body

    var route: FlightRoute? {
        guard let r = response.flightroute else { return nil }
        return FlightRoute(callsign: r.callsign_icao ?? r.callsign, callsignIATA: r.callsign_iata,
                           airline: r.airline?.name, origin: r.origin.model, destination: r.destination.model)
    }
}
