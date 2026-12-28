import CoreLocation
import Foundation

/// Supplies the user position. While tracking, its background session also keeps the app running.
@MainActor
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var position: GeoPoint?
    @Published private(set) var status: CLAuthorizationStatus
    private let manager = CLLocationManager()
    private var background = false

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.pausesLocationUpdatesAutomatically = false
        manager.activityType = .other
    }

    var allowed: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }
    var denied: Bool { status == .denied || status == .restricted }

    func askPermission() {
        if status == .notDetermined { manager.requestWhenInUseAuthorization() }
    }

    func setBackground(_ on: Bool) {
        background = on
        apply()
    }

    func enterForeground() { apply() }

    func enterBackground() {
        if !background { manager.stopUpdatingLocation() }
    }

    private func apply() {
        guard allowed else { return }
        manager.allowsBackgroundLocationUpdates = background
        manager.showsBackgroundLocationIndicator = background
        manager.startUpdatingLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let s = m.authorizationStatus
        Task { @MainActor in
            self.status = s
            self.apply()
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
        guard let c = l.last?.coordinate else { return }
        let p = GeoPoint(lat: c.latitude, lon: c.longitude)
        Task { @MainActor in
            // Ignore small moves so that the interface does not redraw each second.
            if let old = self.position, old.distanceKm(to: p) < 0.05 { return }
            self.position = p
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}
}
