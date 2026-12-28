import SwiftUI

struct SearchScreen: View {
    @EnvironmentObject var store: FlightStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var result: SearchResult?
    @State private var error: String?
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("BA117, BAW117 or G-XWBA", text: $text)
                            .textInputAutocapitalization(.characters).autocorrectionDisabled()
                            .submitLabel(.search).focused($focused).onSubmit(run)
                        if busy { ProgressView() }
                    }
                }
                if let e = error { Section { Label(e, systemImage: "exclamationmark.triangle.fill") } }
                switch result {
                case .found(let list):
                    Section("In range now") {
                        ForEach(list) { a in
                            Button { store.show(a); dismiss() } label: { row(a) }
                        }
                    }
                case .notInAir(let cs, let route):
                    Section {
                        if let r = route { RouteBar(route: r, progress: nil) }
                        Button {
                            Task { await store.trackWhenVisible(callsign: cs, route: route) }
                            store.tab = 1
                            dismiss()
                        } label: { Label("Track \(cs) when it appears", systemImage: "bell.badge") }
                    } header: { Text("Not transmitting now") } footer: {
                        Text("You get a notification when a receiver sees the aircraft.")
                    }
                case nil: EmptyView()
                }
            }
            .navigationTitle("Find a flight").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .onAppear { focused = true }
        }
    }

    private func row(_ a: Aircraft) -> some View {
        HStack {
            Image(systemName: a.phase.symbol).foregroundStyle(Theme.accent).frame(width: 28)
            VStack(alignment: .leading) {
                Text(a.label).font(.headline)
                Text(a.typeName ?? a.typeCode ?? a.hex.uppercased()).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Text(store.prefs.units.altitude(a.altitudeFt)).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private func run() {
        guard !busy, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        busy = true; error = nil; result = nil
        Task {
            do { result = try await store.search(text) } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}
