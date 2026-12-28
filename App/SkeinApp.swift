import SwiftUI

@main
struct SkeinApp: App {
    @StateObject private var store = FlightStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(store.location)
                .environmentObject(store.notifier)
                .tint(Theme.accent)
                .onOpenURL { store.open(url: $0) }
                .onAppear { store.enterForeground() }
        }
        .onChange(of: scenePhase) { p in
            if p == .active { store.enterForeground() }
            if p == .background { store.enterBackground() }
        }
        .backgroundTask(.appRefresh(FlightStore.refreshTaskID)) {
            await store.backgroundRefresh()
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: FlightStore

    var body: some View {
        TabView(selection: $store.tab) {
            MapScreen().tabItem { Label("Map", systemImage: "map.fill") }.tag(0)
            TrackingScreen().tabItem { Label("Tracking", systemImage: "scope") }
                .badge(store.tracked.count).tag(1)
            SettingsScreen().tabItem { Label("Settings", systemImage: "gearshape.fill") }.tag(2)
        }
        .alert("Skein", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.message ?? "") }
    }
}
