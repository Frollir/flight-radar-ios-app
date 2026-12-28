import ActivityKit
import Foundation

@MainActor
final class LiveActivityController {
    typealias LiveActivity = Activity<FlightActivityAttributes>
    /// Called when the user swipes the activity away.
    var onDismiss: ((String) -> Void)?
    private var watchers: [String: Task<Void, Never>] = [:]

    var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    private func current(_ id: String) -> LiveActivity? {
        LiveActivity.activities.first {
            $0.attributes.trackID == id && ($0.activityState == .active || $0.activityState == .stale)
        }
    }

    func isShown(_ id: String) -> Bool { current(id) != nil }

    static func state(_ f: TrackedFlight, units: UnitSystem) -> FlightActivityAttributes.ContentState {
        .init(phase: f.phase, hex: f.hex, aircraft: f.aircraft,
              originCode: f.route?.origin.code, originCity: f.route?.origin.city,
              destCode: f.route?.destination.code, destCity: f.route?.destination.city,
              altitudeFt: f.altitudeFt, speedKt: f.speedKt, heading: f.heading,
              remainingKm: f.remainingKm, progress: f.progress, eta: f.eta,
              updatedAt: Date(), units: units)
    }

    private func content(_ f: TrackedFlight, _ units: UnitSystem) -> ActivityContent<FlightActivityAttributes.ContentState> {
        // No fresh position: mark as stale at once.
        let fresh = f.lastSeen.map { Date().timeIntervalSince($0) < 300 } ?? (f.phase == .waiting)
        return ActivityContent(state: Self.state(f, units: units),
                               staleDate: Date().addingTimeInterval(fresh ? 6 * 60 : 1))
    }

    /// iOS lets an app start a Live Activity only while it is open.
    func start(_ f: TrackedFlight, units: UnitSystem) throws {
        guard current(f.id) == nil else { return }
        let a = try LiveActivity.request(attributes: .init(trackID: f.id, title: f.title),
                                         content: content(f, units), pushType: nil)
        watch(a)
    }

    func update(_ f: TrackedFlight, units: UnitSystem) async {
        await current(f.id)?.update(content(f, units))
    }

    func end(_ f: TrackedFlight, units: UnitSystem, keepFor: TimeInterval) async {
        watchers.removeValue(forKey: f.id)?.cancel()
        guard let a = current(f.id) else { return }
        let policy: ActivityUIDismissalPolicy = keepFor > 0 ? .after(Date().addingTimeInterval(keepFor)) : .immediate
        await a.end(ActivityContent(state: Self.state(f, units: units), staleDate: nil), dismissalPolicy: policy)
    }

    /// Reconnects after launch and removes activities that no longer have a flight.
    func adopt(_ ids: Set<String>) async {
        for a in LiveActivity.activities where a.activityState == .active || a.activityState == .stale {
            if ids.contains(a.attributes.trackID) { watch(a) } else { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private func watch(_ a: LiveActivity) {
        let id = a.attributes.trackID
        watchers[id]?.cancel()
        watchers[id] = Task { [weak self] in
            for await s in a.activityStateUpdates {
                if Task.isCancelled { return }
                // `.ended` first means that iOS reached its 8 hour limit.
                if s == .ended { return }
                if s == .dismissed { self?.onDismiss?(id); return }
            }
        }
    }
}
