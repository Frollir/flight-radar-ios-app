import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum FlightQuery: Hashable {
    case area(GeoPoint, radiusNm: Int)
    case hex(String), callsign(String), registration(String)
}

enum APIError: LocalizedError {
    case offline, busy, badResponse(Int)
    var errorDescription: String? {
        switch self {
        case .offline: return "No connection to flight data"
        case .busy: return "Flight data is busy. Retrying."
        case .badResponse(let c): return "Flight data error \(c)"
        }
    }
}

/// Reads two free ADS-B networks. If one fails, the other one is used for a minute.
actor FlightAPI {
    struct Source {
        var name: String
        var base: String
        var minInterval: TimeInterval
        var nextSlot = Date.distantPast
        var blockedUntil = Date.distantPast
    }

    static let liveSources = [
        Source(name: "airplanes.live", base: "https://api.airplanes.live/v2", minInterval: 1.2),
        Source(name: "adsb.lol", base: "https://api.adsb.lol/v2", minInterval: 1.2),
    ]
    private(set) var sources: [Source]
    private let routeBase: String
    private var routes: [String: FlightRoute?] = [:]
    private let session: URLSession

    init(sources: [Source] = FlightAPI.liveSources, routeBase: String = "https://api.adsbdb.com/v0/callsign/") {
        self.sources = sources
        self.routeBase = routeBase
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 12
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpAdditionalHeaders = ["User-Agent": "Skein/1.0", "Accept": "application/json"]
        session = URLSession(configuration: c)
    }

    static func path(_ q: FlightQuery) -> String {
        func esc(_ s: String) -> String {
            s.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(.init(charactersIn: "-"))) ?? s
        }
        switch q {
        case .area(let p, let r):
            let posix = Locale(identifier: "en_US_POSIX")
            return String(format: "/point/%.4f/%.4f/%d", locale: posix, p.lat, p.lon, min(250, max(5, r)))
        case .hex(let h): return "/hex/" + esc(h.lowercased())
        case .callsign(let c): return "/callsign/" + esc(c.uppercased())
        case .registration(let r): return "/reg/" + esc(r.uppercased())
        }
    }

    func fetch(_ q: FlightQuery) async throws -> [Aircraft] {
        var failure: Error = APIError.busy
        for i in sources.indices where sources[i].blockedUntil <= Date() {
            do {
                try await waitForSlot(i)
                let data = try await get(sources[i].base + Self.path(q))
                return try JSONDecoder().decode(ADSBResponse.self, from: data).aircraft(receivedAt: Date())
            } catch {
                if Task.isCancelled { throw CancellationError() }
                failure = error
                sources[i].blockedUntil = Date().addingTimeInterval(60)
            }
        }
        // With both sources blocked, let the one that recovers first try again soon.
        if sources.allSatisfy({ $0.blockedUntil > Date() }) {
            let i = sources.indices.min { sources[$0].blockedUntil < sources[$1].blockedUntil }!
            sources[i].blockedUntil = min(sources[i].blockedUntil, Date().addingTimeInterval(8))
        }
        throw failure
    }

    /// Accepts ICAO (BAW117) and IATA (BA117) callsigns.
    func route(for callsign: String) async throws -> FlightRoute? {
        let key = callsign.uppercased()
        if let hit = routes[key] { return hit }
        guard let safe = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        do {
            let data = try await get(routeBase + safe)
            let r = try? JSONDecoder().decode(RouteResponse.self, from: data).route
            routes[key] = .some(r)
            return r
        } catch APIError.badResponse(let code) where code == 404 || code == 400 {
            routes[key] = .some(nil)
            return nil
        }
    }

    private func waitForSlot(_ i: Int) async throws {
        let slot = max(Date(), sources[i].nextSlot)
        sources[i].nextSlot = slot.addingTimeInterval(sources[i].minInterval)
        let wait = slot.timeIntervalSinceNow
        if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1e9)) }
    }

    private func get(_ url: String) async throws -> Data {
        guard let u = URL(string: url) else { throw APIError.badResponse(0) }
        let result: (Data, URLResponse)
        do { result = try await session.data(from: u) } catch {
            if Task.isCancelled { throw CancellationError() }
            throw APIError.offline
        }
        let code = (result.1 as? HTTPURLResponse)?.statusCode ?? 0
        if code == 429 { throw APIError.busy }
        guard code == 200 else { throw APIError.badResponse(code) }
        return result.0
    }
}
