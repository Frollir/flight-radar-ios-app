import Foundation

enum FlightPhase: String, Codable, Hashable {
    case waiting, ground, climbing, cruising, descending, landed, lost

    var title: String {
        switch self {
        case .waiting: return "Waiting for signal"
        case .ground: return "On ground"
        case .climbing: return "Climbing"
        case .cruising: return "En route"
        case .descending: return "Descending"
        case .landed: return "Landed"
        case .lost: return "Signal lost"
        }
    }

    var symbol: String {
        switch self {
        case .waiting: return "antenna.radiowaves.left.and.right"
        case .ground: return "circle.dotted"
        case .climbing: return "airplane.departure"
        case .cruising: return "airplane"
        case .descending: return "airplane.arrival"
        case .landed: return "checkmark.circle.fill"
        case .lost: return "wifi.slash"
        }
    }

    var isAirborne: Bool { self == .climbing || self == .cruising || self == .descending }
}
