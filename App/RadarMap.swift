import MapKit
import SwiftUI

extension GeoPoint {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

final class PlaneAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var aircraft: Aircraft
    var title: String? { aircraft.label }

    init(_ a: Aircraft) {
        aircraft = a
        coordinate = a.predicted(at: Date()).coordinate
    }
}

final class PlaneView: MKAnnotationView {
    static let reuseID = "plane"
    private let icon = UIImageView()
    private let tagLabel = UILabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 38, height: 38)
        canShowCallout = false
        collisionMode = .circle
        displayPriority = .required
        icon.contentMode = .center
        addSubview(icon)
        tagLabel.font = .systemFont(ofSize: 10, weight: .semibold)
        tagLabel.textAlignment = .center
        tagLabel.textColor = .label
        tagLabel.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.8)
        tagLabel.layer.cornerRadius = 4
        tagLabel.clipsToBounds = true
        addSubview(tagLabel)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ a: Aircraft, selected: Bool, mapHeading: Double, tag: Bool) {
        icon.image = PlaneGlyph.image(band: .init(a), helicopter: a.isHelicopter, selected: selected)
        icon.transform = .identity
        icon.frame = bounds
        icon.transform = CGAffineTransform(rotationAngle: CGFloat(((a.track ?? 0) - mapHeading) * .pi / 180))
        tagLabel.isHidden = !(tag || selected)
        if !tagLabel.isHidden {
            tagLabel.text = a.label
            let w = tagLabel.intrinsicContentSize.width + 8
            tagLabel.frame = CGRect(x: bounds.midX - w / 2, y: bounds.maxY, width: w, height: 14)
        }
        zPriority = selected ? .max : .defaultUnselected
        accessibilityLabel = "\(a.label), \(a.phase.title)"
    }
}

struct RadarMap: UIViewRepresentable {
    @ObservedObject var store: FlightStore
    var showsUser: Bool

    func makeCoordinator() -> Coordinator { Coordinator(store) }

    func makeUIView(context: Context) -> MKMapView {
        let m = MKMapView()
        m.delegate = context.coordinator
        m.isPitchEnabled = false
        m.showsCompass = true
        m.register(PlaneView.self, forAnnotationViewWithReuseIdentifier: PlaneView.reuseID)
        m.setRegion(Coordinator.region(store.area), animated: false)
        context.coordinator.start(m)
        return m
    }

    func updateUIView(_ m: MKMapView, context: Context) {
        context.coordinator.sync(m, showsUser: showsUser)
    }

    static func dismantleUIView(_ m: MKMapView, coordinator: Coordinator) { coordinator.stop() }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
        private let store: FlightStore
        private var planes: [String: PlaneAnnotation] = [:]
        private var timer: Timer?
        private weak var map: MKMapView?
        private var satellite: Bool?
        private var trailCount = -1
        private var trailOwner: String?
        private var shownRoute: FlightRoute?
        private var trailLine: MKPolyline?
        private var routeLine: MKGeodesicPolyline?

        init(_ s: FlightStore) { store = s }

        static func region(_ a: MapArea) -> MKCoordinateRegion {
            MKCoordinateRegion(center: a.center.coordinate,
                               span: MKCoordinateSpan(latitudeDelta: min(120, a.latSpan), longitudeDelta: min(200, a.lonSpan)))
        }

        func start(_ m: MKMapView) {
            map = m
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in self?.tick() }
            }
        }

        func stop() { timer?.invalidate() }

        private var closeZoom: Bool { (map?.region.span.latitudeDelta ?? 99) < 1.2 }

        /// Moves aircraft between reports. When zoomed out, moves only the selected one.
        private func tick() {
            guard let m = map, m.window != nil, UIApplication.shared.applicationState == .active else { return }
            let now = Date().addingTimeInterval(1)
            let list: [PlaneAnnotation]
            if m.region.span.latitudeDelta < 4 {
                list = m.annotations(in: m.visibleMapRect).compactMap { $0 as? PlaneAnnotation }
            } else {
                list = store.selectedID.flatMap { planes[$0] }.map { [$0] } ?? []
            }
            UIView.animate(withDuration: 1, delay: 0, options: [.curveLinear, .allowUserInteraction]) {
                for p in list { p.coordinate = p.aircraft.predicted(at: now).coordinate }
            }
        }

        func sync(_ m: MKMapView, showsUser: Bool) {
            if m.showsUserLocation != showsUser { m.showsUserLocation = showsUser }
            if satellite != store.prefs.satellite {
                satellite = store.prefs.satellite
                if store.prefs.satellite {
                    let c = MKHybridMapConfiguration()
                    c.pointOfInterestFilter = MKPointOfInterestFilter(including: [.airport])
                    m.preferredConfiguration = c
                } else {
                    let c = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
                    c.pointOfInterestFilter = MKPointOfInterestFilter(including: [.airport])
                    m.preferredConfiguration = c
                }
            }

            let wanted = store.aircraft.filter { store.prefs.showGround || !$0.value.onGround || $0.key == store.selectedID }
            let gone = planes.filter { wanted[$0.key] == nil }
            if !gone.isEmpty {
                m.removeAnnotations(Array(gone.values))
                gone.keys.forEach { planes[$0] = nil }
            }
            var fresh: [PlaneAnnotation] = []
            let now = Date()
            let animated = m.region.span.latitudeDelta < 4
            for (id, a) in wanted {
                if let p = planes[id] {
                    p.aircraft = a
                    if !animated && id != store.selectedID { p.coordinate = a.predicted(at: now).coordinate }
                } else {
                    let p = PlaneAnnotation(a)
                    planes[id] = p
                    fresh.append(p)
                }
            }
            if !fresh.isEmpty { m.addAnnotations(fresh) }

            let chosen = m.selectedAnnotations.compactMap { $0 as? PlaneAnnotation }.first
            if chosen?.aircraft.hex != store.selectedID {
                if let c = chosen { m.deselectAnnotation(c, animated: false) }
                if let id = store.selectedID, let p = planes[id] { m.selectAnnotation(p, animated: false) }
            }
            restyle(m)
            drawLines(m)

            if let f = store.focus {
                m.setRegion(m.regionThatFits(Self.region(f)), animated: true)
                DispatchQueue.main.async { self.store.focus = nil }
            } else if store.following, let a = store.selected {
                m.setCenter(a.predicted(at: now).coordinate, animated: true)
            }
        }

        private func restyle(_ m: MKMapView) {
            for (id, p) in planes {
                (m.view(for: p) as? PlaneView)?.show(p.aircraft, selected: id == store.selectedID,
                                                     mapHeading: m.camera.heading, tag: closeZoom)
            }
        }

        private func drawLines(_ m: MKMapView) {
            if shownRoute != store.selectedRoute {
                shownRoute = store.selectedRoute
                if let l = routeLine { m.removeOverlay(l); routeLine = nil }
                if let r = shownRoute {
                    let pts = [r.origin.position.coordinate, r.destination.position.coordinate]
                    let l = MKGeodesicPolyline(coordinates: pts, count: 2)
                    routeLine = l
                    m.addOverlay(l, level: .aboveRoads)
                }
            }
            if trailCount != store.trail.count || trailOwner != store.selectedID {
                trailCount = store.trail.count
                trailOwner = store.selectedID
                if let l = trailLine { m.removeOverlay(l); trailLine = nil }
                if store.trail.count > 1 {
                    let pts = store.trail.map(\.coordinate)
                    let l = MKPolyline(coordinates: pts, count: pts.count)
                    trailLine = l
                    m.addOverlay(l, level: .aboveRoads)
                }
            }
        }

        // MARK: Delegate

        func mapView(_ m: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let p = annotation as? PlaneAnnotation else { return nil }
            let v = m.dequeueReusableAnnotationView(withIdentifier: PlaneView.reuseID, for: p)
            (v as? PlaneView)?.show(p.aircraft, selected: p.aircraft.hex == store.selectedID,
                                    mapHeading: m.camera.heading, tag: closeZoom)
            return v
        }

        func mapView(_ m: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKPolylineRenderer(polyline: line)
            r.strokeColor = PlaneGlyph.selectedColor
            if line is MKGeodesicPolyline {
                r.lineWidth = 2
                r.lineDashPattern = [4, 6]
                r.alpha = 0.7
            } else {
                r.lineWidth = 3.5
            }
            return r
        }

        func mapView(_ m: MKMapView, didSelect view: MKAnnotationView) {
            guard let p = view.annotation as? PlaneAnnotation else { return }
            let hex = p.aircraft.hex
            DispatchQueue.main.async { self.store.select(hex) }
        }

        func mapView(_ m: MKMapView, didDeselect view: MKAnnotationView) {
            guard let p = view.annotation as? PlaneAnnotation else { return }
            let hex = p.aircraft.hex
            DispatchQueue.main.async {
                let still = m.selectedAnnotations.contains { $0 is PlaneAnnotation }
                if !still, self.store.selectedID == hex { self.store.select(nil) }
            }
        }

        func mapView(_ m: MKMapView, regionWillChangeAnimated animated: Bool) {
            // A touch by the user stops the follow mode.
            let touched = m.subviews.first?.gestureRecognizers?.contains { $0.state == .began || $0.state == .ended } ?? false
            if touched, store.following { DispatchQueue.main.async { self.store.following = false } }
        }

        func mapView(_ m: MKMapView, regionDidChangeAnimated animated: Bool) {
            restyle(m)
            let r = m.region
            let a = MapArea(center: GeoPoint(lat: r.center.latitude, lon: r.center.longitude),
                            latSpan: r.span.latitudeDelta, lonSpan: r.span.longitudeDelta)
            DispatchQueue.main.async { self.store.mapMoved(to: a) }
        }
    }
}
