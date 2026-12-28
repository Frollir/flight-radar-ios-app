import ActivityKit
import BackgroundTasks
import Combine
import Foundation

struct MapArea: Codable, Equatable {
    var center: GeoPoint
    var latSpan: Double
    var lonSpan: Double
    /// Radius that covers the visible map, in nautical miles.
    var radiusNm: Double {
        let corner = GeoPoint(lat: min(89, center.lat + latSpan / 2), lon: center.lon)
        let side = GeoPoint(lat: center.lat, lon: center.lon + min(179, lonSpan / 2))
        return hypot(center.distanceKm(to: corner), center.distanceKm(to: side)) / 1.852
    }
}

enum SearchResult: Equatable {
    case found([Aircraft])
    case notInAir(callsign: String, route: FlightRoute?)
}

@MainActor
final class FlightStore: ObservableObject {
    static let refreshTaskID = "skein.refresh"
    static let maxTracked = 5

    @Published private(set) var aircraft: [String: Aircraft] = [:]
    @Published private(set) var trail: [GeoPoint] = []
    @Published private(set) var selectedID: String?
    @Published private(set) var selectedRoute: FlightRoute?
    @Published private(set) var tracked: [TrackedFlight] = Disk.load("tracked", as: [TrackedFlight].self) ?? []
    @Published private(set) var dataError: String?
    @Published private(set) var loaded = false
    @Published var following = false
    @Published var message: String?
    @Published var tab = 0
    @Published var focus: MapArea?
    @Published var prefs: Prefs = Disk.load("prefs", as: Prefs.self) ?? Prefs() {
        didSet {
            guard prefs != oldValue else { return }
            Disk.save(prefs, "prefs")
            prefsChanged(from: oldValue)
        }
    }

    private(set) var area: MapArea = Disk.load("area", as: MapArea.self)
        ?? MapArea(center: GeoPoint(lat: 51.3, lon: 0.2), latSpan: 3, lonSpan: 3)
    let hasSavedArea = Disk.load("area", as: MapArea.self) != nil

    let api = FlightAPI()
    let location = LocationService()
    let notifier = Notifier()
    let live = LiveActivityController()

    private var trails: [String: [GeoPoint]] = [:]
    private var hiddenLive: Set<String> = Set(Disk.load("hiddenLive", as: [String].self) ?? [])
    private var nearby = NearbyFilter()
    private var active = false
    private var mapTask: Task<Void, Never>?
    private var trackTask: Task<Void, Never>?
    private var nearbyTask: Task<Void, Never>?

    init() {
        notifier.onOpen = { [weak self] hex in Task { await self?.open(hex: hex) } }
        live.onDismiss = { [weak self] id in self?.setHidden(id, true) }
        let ids = Set(tracked.map(\.id))
        Task { await live.adopt(ids) }
        restartTracking()
        restartNearby()
        updateBackground()
    }

    var selected: Aircraft? { selectedID.flatMap { aircraft[$0] } }
    var zoomedOut: Bool { area.radiusNm > 260 }

    // MARK: Life cycle

    func enterForeground() {
        active = true
        location.enterForeground()
        updateBackground()
        restartMap(delay: 0)
        restartTracking()
        restartNearby()
        // iOS ends an activity after 8 hours. Start it again when the app opens.
        for f in tracked where f.phase != .landed && !hiddenLive.contains(f.id) { try? live.start(f, units: prefs.units) }
        Task { await notifier.refresh() }
    }

    func enterBackground() {
        active = false
        mapTask?.cancel()
        location.enterBackground()
        scheduleRefresh()
    }

    func scheduleRefresh() {
        guard !tracked.isEmpty || prefs.nearby else { return }
        let r = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        r.earliestBeginDate = Date().addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }

    func backgroundRefresh() async {
        scheduleRefresh()
        await pollTracked()
        if prefs.nearby { await pollNearby() }
    }

    private func updateBackground() {
        let flying = tracked.contains { $0.phase != .landed }
        location.setBackground((prefs.background && flying) || prefs.nearby)
    }

    private func prefsChanged(from old: Prefs) {
        if prefs.background != old.background || prefs.nearby != old.nearby { updateBackground() }
        if prefs.nearby != old.nearby {
            if prefs.nearby {
                location.askPermission()
                Task { await notifier.askPermission() }
            }
            restartNearby()
        }
        if prefs.units != old.units {
            Task { for f in tracked { await live.update(f, units: prefs.units) } }
        }
    }

    // MARK: Map traffic

    func mapMoved(to new: MapArea) {
        let moved = area.center.distanceKm(to: new.center) / 1.852 > area.radiusNm * 0.1
        let zoomed = abs(new.radiusNm - area.radiusNm) > area.radiusNm * 0.1
        area = new
        Disk.save(new, "area")
        if (moved || zoomed) && !following { restartMap(delay: 0.6) }
    }

    private func restartMap(delay: Double) {
        mapTask?.cancel()
        guard active else { return }
        mapTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1e9))
            while !Task.isCancelled {
                await self?.pollMap()
                try? await Task.sleep(nanoseconds: 6_000_000_000)
            }
        }
    }

    private func pollMap() async {
        do {
            let list = try await api.fetch(.area(area.center, radiusNm: Int(area.radiusNm.rounded(.up))))
            if Task.isCancelled { return }
            var next = Dictionary(list.map { ($0.hex, $0) }, uniquingKeysWith: { a, _ in a })
            if let id = selectedID, next[id] == nil {
                next[id] = try await api.fetch(.hex(id)).first ?? aircraft[id]
                if Task.isCancelled { return }
            }
            for (k, a) in next { addTrail(k, a.position) }
            trails = trails.filter { next[$0.key] != nil || $0.key == selectedID }
            // Selection can change during the request.
            if let id = selectedID, next[id] == nil { next[id] = aircraft[id] }
            aircraft = next
            if let a = selected, let r = selectedRoute, !r.fits(a) { selectedRoute = nil }
            if let id = selectedID { trail = trails[id] ?? [] }
            loaded = true
            dataError = nil
        } catch is CancellationError {
        } catch {
            dataError = error.localizedDescription
        }
    }

    private func addTrail(_ hex: String, _ p: GeoPoint) {
        if let last = trails[hex]?.last, last.distanceKm(to: p) < 0.1 { return }
        trails[hex, default: []].append(p)
        if trails[hex]!.count > 400 { trails[hex]!.removeFirst() }
    }

    // MARK: Selection

    func select(_ hex: String?) {
        guard hex != selectedID else { return }
        selectedID = hex
        selectedRoute = nil
        following = false
        trail = hex.flatMap { trails[$0] } ?? []
        guard let hex = hex, let a = aircraft[hex] else { return }
        if let r = tracked.first(where: { $0.hex == hex })?.route, r.fits(a) { selectedRoute = r; return }
        guard let cs = a.callsign else { return }
        Task {
            guard let r = try? await api.route(for: cs), r.fits(a), selectedID == hex else { return }
            selectedRoute = r
        }
    }

    func show(_ a: Aircraft) {
        aircraft[a.hex] = a
        addTrail(a.hex, a.position)
        tab = 0
        select(a.hex)
        focus = MapArea(center: a.position, latSpan: 1.6, lonSpan: 1.6)
    }

    func open(hex: String) async {
        do {
            if let a = try await api.fetch(.hex(hex)).first { show(a) } else { message = "This aircraft is not transmitting now." }
        } catch { message = error.localizedDescription }
    }

    func open(url: URL) {
        guard url.scheme == "skein" else { return }
        let id = url.lastPathComponent
        if url.host == "flight", !id.isEmpty { Task { await open(hex: id) } } else { tab = 1 }
    }

    // MARK: Search

    /// Finds a callsign, IATA flight number, registration or hex address.
    func search(_ text: String) async throws -> SearchResult {
        let q = text.uppercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let plain = q.filter { $0 != "-" }
        guard !plain.isEmpty else { return .found([]) }
        var route: FlightRoute?
        if !q.contains("-") { route = try? await api.route(for: plain) }
        let callsign = route?.callsign ?? plain
        var hits = try await api.fetch(.callsign(callsign))
        if hits.isEmpty { hits = try await api.fetch(.registration(q)) }
        if hits.isEmpty, plain.count == 6, plain.allSatisfy(\.isHexDigit) { hits = try await api.fetch(.hex(plain)) }
        return hits.isEmpty ? .notInAir(callsign: callsign, route: route) : .found(hits)
    }

    // MARK: Tracking

    func isTracked(_ a: Aircraft) -> Bool { tracked.contains { $0.hex == a.hex } }

    func track(_ a: Aircraft) async {
        var f = TrackedFlight(id: a.hex, title: a.label, callsign: a.callsign, hex: a.hex)
        if selectedID == a.hex { f.route = selectedRoute }
        if f.route == nil, let cs = a.callsign, let r = try? await api.route(for: cs), r.fits(a) { f.route = r }
        await add(TrackEngine.step(f, with: a, now: Date()).0)
    }

    func trackWhenVisible(callsign: String, route: FlightRoute?) async {
        await add(TrackedFlight(id: "cs-" + callsign, title: callsign, callsign: callsign, route: route))
    }

    private func add(_ f: TrackedFlight) async {
        guard !tracked.contains(where: { $0.id == f.id || ($0.hex != nil && $0.hex == f.hex) }) else { return }
        guard tracked.count < Self.maxTracked else {
            message = "You can track \(Self.maxTracked) flights at a time. Stop one first."
            return
        }
        tracked.append(f)
        saveTracked()
        setHidden(f.id, false)
        startLive(f)
        if prefs.background { location.askPermission() }
        updateBackground()
        restartTracking()
        await notifier.askPermission()
    }

    func startLive(_ f: TrackedFlight) {
        guard live.enabled else {
            message = "Live Activities are off. Turn them on in iOS Settings for Skein."
            return
        }
        do {
            try live.start(f, units: prefs.units)
            setHidden(f.id, false)
        } catch ActivityAuthorizationError.unsupportedTarget {
            message = "Tracking works, but the Live Activity needs a direct install. It cannot run in LiveContainer."
        } catch { message = "iOS did not start the Live Activity: \(error.localizedDescription)" }
    }

    func stopTracking(_ f: TrackedFlight) {
        tracked.removeAll { $0.id == f.id }
        saveTracked()
        setHidden(f.id, false)
        updateBackground()
        Task { await live.end(f, units: prefs.units, keepFor: 0) }
    }

    private func setHidden(_ id: String, _ on: Bool) {
        if on { hiddenLive.insert(id) } else { hiddenLive.remove(id) }
        Disk.save(Array(hiddenLive), "hiddenLive")
        objectWillChange.send()
    }

    private func saveTracked() { Disk.save(tracked, "tracked") }

    private func restartTracking() {
        trackTask?.cancel()
        guard !tracked.isEmpty else { return }
        trackTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self = self, !self.tracked.isEmpty else { return }
                await self.pollTracked()
                let s: UInt64 = self.active ? 15 : 30
                try? await Task.sleep(nanoseconds: s * 1_000_000_000)
            }
        }
    }

    private func pollTracked() async {
        for id in tracked.map(\.id) {
            guard let old = tracked.first(where: { $0.id == id }), old.phase != .landed else { continue }
            let seen: Aircraft?
            do {
                if let hex = old.hex { seen = try await api.fetch(.hex(hex)).first }
                else if let cs = old.callsign { seen = try await api.fetch(.callsign(cs)).first }
                else { continue }
            } catch {
                // A network error is not a lost signal. Keep the last state.
                if Task.isCancelled { return }
                dataError = error.localizedDescription
                continue
            }
            // The user can stop tracking during the request.
            guard let i = tracked.firstIndex(where: { $0.id == id }) else { continue }
            let (new, events) = TrackEngine.step(tracked[i], with: seen, now: Date())
            tracked[i] = new
            saveTracked()
            for e in events { notifier.send(e, for: new, prefs: prefs) }
            if new.phase == .landed {
                await live.end(new, units: prefs.units, keepFor: 20 * 60)
                updateBackground()
            } else {
                await live.update(new, units: prefs.units)
            }
        }
    }

    // MARK: Nearby

    private func restartNearby() {
        nearbyTask?.cancel()
        guard prefs.nearby else { return }
        nearbyTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pollNearby()
                try? await Task.sleep(nanoseconds: 45_000_000_000)
            }
        }
    }

    private func pollNearby() async {
        guard let me = location.position else { return }
        let nm = Int((prefs.nearbyRadiusKm / 1.852).rounded(.up))
        guard let list = try? await api.fetch(.area(me, radiusNm: nm)) else { return }
        for (a, km) in nearby.pick(list, around: me, radiusKm: prefs.nearbyRadiusKm, maxAltFt: prefs.nearbyMaxAltFt, now: Date()) {
            let dir = GeoPoint.compass(me.bearing(to: a.position))
            let kind = a.typeName ?? a.typeCode ?? "Aircraft"
            notifier.send(title: "\(a.label) is nearby",
                          body: "\(kind), \(prefs.units.distance(km)) \(dir) of you at \(prefs.units.altitude(a.altitudeFt)).",
                          hex: a.hex, thread: "nearby")
        }
    }
}
