import SwiftUI

struct TrackingScreen: View {
    @EnvironmentObject var store: FlightStore

    var body: some View {
        NavigationStack {
            Group {
                if store.tracked.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "scope").font(.system(size: 44)).foregroundStyle(Theme.accent)
                        Text("No tracked flights").font(.title3.bold())
                        Text("Select an aircraft on the map, then tap Track live.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("Open map") { store.tab = 0 }.buttonStyle(.borderedProminent)
                    }
                    .padding(32)
                } else {
                    List {
                        ForEach(store.tracked) { f in
                            TrackedRow(flight: f)
                                .swipeActions {
                                    Button("Stop", role: .destructive) { store.stopTracking(f) }
                                }
                        }
                    }
                }
            }
            .navigationTitle("Tracking")
        }
    }
}

struct TrackedRow: View {
    @EnvironmentObject var store: FlightStore
    var flight: TrackedFlight

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(flight.title).font(.headline)
                Spacer()
                Label(flight.phase.title, systemImage: flight.phase.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(flight.phase == .lost ? Color.secondary : Theme.accent)
            }
            if let r = flight.route { RouteBar(route: r, progress: flight.progress) }
            if flight.lastSeen != nil {
                HStack {
                    Stat(name: "Altitude", value: store.prefs.units.altitude(flight.altitudeFt))
                    Stat(name: "Speed", value: store.prefs.units.speed(flight.speedKt))
                    Stat(name: "Est. arrival", value: flight.eta?.formatted(date: .omitted, time: .shortened) ?? "–")
                }
            }
            HStack {
                if let hex = flight.hex {
                    Button("Show on map") { Task { await store.open(hex: hex) } }
                }
                Spacer()
                if flight.phase == .landed {
                    Button("Remove") { store.stopTracking(flight) }
                } else if !store.live.isShown(flight.id) {
                    Button("Start Live Activity") { store.startLive(flight) }
                }
            }
            .buttonStyle(.borderless).font(.subheadline.weight(.semibold))
            if let d = flight.lastSeen {
                Text("Last signal \(d, style: .relative) ago").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}
