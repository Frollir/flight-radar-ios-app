import SwiftUI
import UIKit

struct SettingsScreen: View {
    @EnvironmentObject var store: FlightStore
    @EnvironmentObject var location: LocationService
    @EnvironmentObject var notifier: Notifier

    var body: some View {
        NavigationStack {
            Form {
                if notifier.denied || location.denied {
                    Section {
                        if notifier.denied { Label("Notifications are off", systemImage: "bell.slash.fill") }
                        if location.denied { Label("Location is off", systemImage: "location.slash.fill") }
                        Button("Open iOS Settings") {
                            if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                        }
                    }
                }
                Section("Display") {
                    Picker("Units", selection: $store.prefs.units) {
                        ForEach(UnitSystem.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Toggle("Show aircraft on ground", isOn: $store.prefs.showGround)
                }
                Section {
                    Toggle("Update in background", isOn: $store.prefs.background)
                } header: { Text("Live tracking") } footer: {
                    Text("Uses low-accuracy location to keep Skein running while you track a flight. Without it, the Live Activity shows an estimate until iOS lets the app refresh. Do not force quit the app.")
                }
                Section("Tracked flight alerts") {
                    Toggle("Takeoff", isOn: $store.prefs.alertDeparture)
                    Toggle("30 minutes to arrival", isOn: $store.prefs.alertArrival)
                    Toggle("Landing", isOn: $store.prefs.alertLanding)
                    Toggle("Signal found or lost", isOn: $store.prefs.alertSignal)
                    Toggle("Emergency code", isOn: $store.prefs.alertEmergency)
                }
                Section {
                    Toggle("Aircraft near me", isOn: $store.prefs.nearby)
                    if store.prefs.nearby {
                        VStack(alignment: .leading) {
                            Text("Within \(store.prefs.units.distance(store.prefs.nearbyRadiusKm))")
                            Slider(value: $store.prefs.nearbyRadiusKm, in: 2...50, step: 1) { Text("Radius") }
                        }
                        Picker("Below", selection: $store.prefs.nearbyMaxAltFt) {
                            ForEach([5000, 10000, 20000, 60000], id: \.self) { Text(store.prefs.units.altitude($0)).tag($0) }
                        }
                    }
                } header: { Text("Nearby alerts") } footer: {
                    Text("Your position goes to the flight data service as the search area.")
                }
                Section("Marker colors") {
                    ForEach(PlaneGlyph.Band.allCases, id: \.self) { b in
                        HStack {
                            Image(uiImage: PlaneGlyph.image(band: b, helicopter: false, selected: false)).frame(width: 30)
                            Text(b.title)
                        }
                    }
                }
                Section {
                    Link("airplanes.live", destination: URL(string: "https://airplanes.live")!)
                    Link("adsb.lol (ODbL 1.0)", destination: URL(string: "https://adsb.lol")!)
                    Link("adsbdb.com (routes)", destination: URL(string: "https://www.adsbdb.com")!)
                } header: { Text("Data") } footer: {
                    Text("Volunteer receivers supply this data. It can be late, incomplete or wrong. Do not use it for navigation.")
                }
            }
            .navigationTitle("Settings")
        }
    }
}
