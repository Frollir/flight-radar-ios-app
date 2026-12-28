import Foundation
import UserNotifications

@MainActor
final class Notifier: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var denied = false
    var onOpen: ((String) -> Void)?
    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
    }

    func askPermission() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        await refresh()
    }

    func refresh() async {
        denied = await center.notificationSettings().authorizationStatus == .denied
    }

    func send(title: String, body: String, hex: String?, thread: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        c.threadIdentifier = thread
        if let hex = hex { c.userInfo = ["hex": hex] }
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    func send(_ e: FlightEvent, for f: TrackedFlight, prefs: Prefs) {
        let to = f.route.map { " \($0.destination.city) (\($0.destination.code))" }
        let text: (Bool, String, String)
        switch e {
        case .signalFound:
            text = (prefs.alertSignal, "\(f.title) is transmitting", "\(f.phase.title). Tracking started.")
        case .tookOff:
            text = (prefs.alertDeparture, "\(f.title) took off", to.map { "Now flying to" + $0 + "." } ?? "The aircraft is in the air.")
        case .arrivingSoon(let m):
            text = (prefs.alertArrival, "\(f.title) arrives in about \(m) min", to.map { "Approaching" + $0 + "." } ?? "")
        case .landed:
            text = (prefs.alertLanding, "\(f.title) landed", to.map { "Arrived at" + $0 + "." } ?? "The aircraft is on the ground.")
        case .probablyLanded:
            text = (prefs.alertLanding, "\(f.title) probably landed", "The signal stopped at low altitude near" + (to ?? " the destination") + ".")
        case .signalLost:
            text = (prefs.alertSignal, "\(f.title): signal lost", "No position for 10 minutes. This is normal over oceans.")
        case .emergency(let s):
            text = (prefs.alertEmergency, "\(f.title): emergency code", s)
        }
        if text.0 { send(title: text.1, body: text.2, hex: f.hex, thread: f.id) }
    }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let hex = r.notification.request.content.userInfo["hex"] as? String
        // UIKit needs this answer on the main thread.
        DispatchQueue.main.async {
            if let hex = hex { self.onOpen?(hex) }
            done()
        }
    }
}
