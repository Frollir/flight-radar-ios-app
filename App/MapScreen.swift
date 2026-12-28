import SwiftUI

/// Draws only the label. iOS adds no tint or Button Shapes background.
struct BareButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle()).opacity(configuration.isPressed ? 0.6 : 1)
    }
}

struct MapScreen: View {
    @EnvironmentObject var store: FlightStore
    @EnvironmentObject var location: LocationService
    @State private var searching = false
    @State private var waitingForLocation = false

    var body: some View {
        ZStack(alignment: .top) {
            RadarMap(store: store, showsUser: location.allowed).ignoresSafeArea(edges: .top)
            VStack(spacing: 10) {
                Button { searching = true } label: {
                    HStack {
                        Image(systemName: "magnifyingglass")
                        Text("Flight, callsign or registration")
                        Spacer()
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14).frame(height: 46)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(BareButtonStyle())
                HStack(alignment: .top) {
                    status
                    Spacer()
                    VStack(spacing: 0) {
                        round(store.prefs.satellite ? "map" : "globe.europe.africa.fill", "Change map style") { store.prefs.satellite.toggle() }
                        Divider().frame(width: 44)
                        round("location.fill", "Go to my location", action: goToMe)
                    }
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
                Spacer()
                if let a = store.selected {
                    FlightCard(aircraft: a).transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .animation(.easeOut(duration: 0.2), value: store.selectedID)
        }
        .sheet(isPresented: $searching) { SearchScreen() }
        .onAppear {
            if !store.hasSavedArea { waitingForLocation = true }
            location.askPermission()
        }
        .onChange(of: location.position) { p in
            guard waitingForLocation, let p = p else { return }
            waitingForLocation = false
            store.focus = MapArea(center: p, latSpan: 2, lonSpan: 2)
        }
    }

    @ViewBuilder private var status: some View {
        Group {
            if let e = store.dataError {
                Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.accent)
            } else if !store.loaded {
                Label("Loading traffic", systemImage: "dot.radiowaves.left.and.right")
            } else if store.zoomedOut {
                Label("Zoom in to see all traffic", systemImage: "plus.magnifyingglass")
            } else {
                Label("\(store.aircraft.count) aircraft", systemImage: "airplane")
            }
        }
        .font(.footnote.weight(.semibold))
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
    }

    private func round(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                .foregroundStyle(Theme.accent)
        }
        .buttonStyle(BareButtonStyle())
        .accessibilityLabel(label)
    }

    private func goToMe() {
        if location.denied { store.message = "Location is off. Turn it on in iOS Settings for Skein."; return }
        if let p = location.position {
            store.following = false
            store.focus = MapArea(center: p, latSpan: 1.5, lonSpan: 1.5)
        } else {
            waitingForLocation = true
            location.askPermission()
        }
    }
}

struct Stat: View {
    var name: String
    var value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct RouteBar: View {
    var route: FlightRoute
    var progress: Double?
    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(route.origin.code).font(.title3.bold())
                GeometryReader { g in
                    let x = g.size.width * CGFloat(min(1, max(0, progress ?? 0)))
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary).frame(height: 4)
                        Capsule().fill(Theme.accent).frame(width: x, height: 4)
                        if progress != nil {
                            Image(systemName: "airplane").foregroundStyle(Theme.accent)
                                .offset(x: min(max(0, x - 9), max(0, g.size.width - 18)))
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 22)
                Text(route.destination.code).font(.title3.bold())
            }
            HStack {
                Text(route.origin.city)
                Spacer()
                Text(route.destination.city)
            }
            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("From \(route.origin.city) to \(route.destination.city)")
    }
}

struct FlightCard: View {
    @EnvironmentObject var store: FlightStore
    var aircraft: Aircraft
    @State private var more = false
    @State private var busy = false

    var body: some View {
        let u = store.prefs.units
        let est = store.selectedRoute?.estimate(for: aircraft, now: Date())
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(aircraft.label).font(.title2.bold())
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button { store.select(nil) } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.secondary)
                        .frame(width: 32, height: 32).background(.quaternary, in: Circle())
                }
                .buttonStyle(BareButtonStyle())
                .accessibilityLabel("Close")
            }
            if let e = aircraft.emergency {
                Label("Squawk \(aircraft.squawk ?? ""): \(e)", systemImage: "exclamationmark.octagon.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.red)
            }
            if let r = store.selectedRoute { RouteBar(route: r, progress: est?.progress) }
            HStack {
                Stat(name: "Altitude", value: aircraft.onGround ? "Ground" : u.altitude(aircraft.altitudeFt))
                Stat(name: "Speed", value: u.speed(aircraft.speedKt))
                if let eta = est?.eta {
                    Stat(name: "Est. arrival", value: eta.formatted(date: .omitted, time: .shortened))
                } else {
                    Stat(name: "Heading", value: heading)
                }
            }
            if more {
                Divider()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
                    Stat(name: "Climb rate", value: u.climb(aircraft.verticalFpm))
                    Stat(name: "Heading", value: heading)
                    Stat(name: "Squawk", value: aircraft.squawk ?? "–")
                    Stat(name: "Registration", value: aircraft.registration ?? "–")
                    Stat(name: "Hex", value: aircraft.hex.uppercased())
                    Stat(name: "To go", value: u.distance(est?.remainingKm))
                }
            }
            HStack(spacing: 10) {
                Button(action: toggleTrack) {
                    Label(tracking ? "Stop tracking" : "Track live", systemImage: tracking ? "stop.fill" : "scope")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).disabled(busy)
                Button { store.following.toggle() } label: {
                    Image(systemName: store.following ? "lock.fill" : "lock.open")
                }
                .buttonStyle(.bordered).accessibilityLabel(store.following ? "Stop following on map" : "Follow on map")
                Button { withAnimation(.easeOut(duration: 0.2)) { more.toggle() } } label: {
                    Image(systemName: more ? "chevron.down" : "chevron.up")
                }
                .buttonStyle(.bordered).accessibilityLabel(more ? "Less detail" : "More detail")
            }
            .controlSize(.large)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .frame(maxWidth: 520)
    }

    private var subtitle: String {
        let parts = [store.selectedRoute?.airline, aircraft.typeName ?? aircraft.typeCode].compactMap { $0 }
        return parts.isEmpty ? aircraft.phase.title : parts.joined(separator: " · ")
    }
    private var heading: String {
        aircraft.track.map { "\(Int($0))° \(GeoPoint.compass($0))" } ?? "–"
    }
    private var tracking: Bool { store.isTracked(aircraft) }

    private func toggleTrack() {
        if let f = store.tracked.first(where: { $0.hex == aircraft.hex }) { store.stopTracking(f); return }
        busy = true
        Task { await store.track(aircraft); busy = false }
    }
}
