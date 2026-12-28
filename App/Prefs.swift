import Foundation

struct Prefs: Codable, Equatable {
    var units: UnitSystem = .aviation
    var satellite = false
    var showGround = true
    var background = true
    var alertDeparture = true
    var alertArrival = true
    var alertLanding = true
    var alertSignal = true
    var alertEmergency = true
    var nearby = false
    var nearbyRadiusKm: Double = 15
    var nearbyMaxAltFt = 20000
}

/// JSON values in UserDefaults.
enum Disk {
    static func load<T: Decodable>(_ key: String, as type: T.Type) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    static func save<T: Encodable>(_ value: T, _ key: String) {
        if let d = try? JSONEncoder().encode(value) { UserDefaults.standard.set(d, forKey: key) }
    }
}
