import ActivityKit
import SwiftUI
import WidgetKit

@main
struct SkeinLiveBundle: WidgetBundle {
    var body: some Widget { FlightLiveActivity() }
}

typealias FlightState = FlightActivityAttributes.ContentState

struct FlightLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FlightActivityAttributes.self) { ctx in
            LockScreen(title: ctx.attributes.title, s: ctx.state, stale: ctx.isStale)
                .activityBackgroundTint(Theme.ink)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(link(ctx.state))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Place(code: ctx.state.originCode, city: ctx.state.originCity, side: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Place(code: ctx.state.destCode, city: ctx.state.destCity, side: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(ctx.attributes.title).font(.headline)
                        Text(ctx.isStale ? "Estimated" : ctx.state.phase.title).font(.caption).foregroundColor(Theme.accent)
                    }
                    .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        RouteProgress(s: ctx.state)
                        Numbers(s: ctx.state)
                    }
                }
            } compactLeading: {
                HeadingPlane(s: ctx.state)
            } compactTrailing: {
                Countdown(s: ctx.state).font(.caption.weight(.semibold)).frame(maxWidth: 56)
            } minimal: {
                HeadingPlane(s: ctx.state)
            }
            .widgetURL(link(ctx.state))
            .keylineTint(Theme.accent)
        }
    }

    private func link(_ s: FlightState) -> URL? {
        URL(string: s.hex.map { "skein://flight/" + $0 } ?? "skein://tracking")
    }
}

struct HeadingPlane: View {
    var s: FlightState
    var body: some View {
        if s.phase.isAirborne, let h = s.heading {
            // The SF Symbol points east.
            Image(systemName: "airplane").rotationEffect(.degrees(h - 90)).foregroundColor(Theme.accent)
        } else {
            Image(systemName: s.phase.symbol).foregroundColor(Theme.accent)
        }
    }
}

/// Counts down without updates from the app.
struct Countdown: View {
    var s: FlightState
    var body: some View {
        if let eta = s.eta, eta > s.updatedAt {
            Text(timerInterval: s.updatedAt...eta, countsDown: true)
                .monospacedDigit().multilineTextAlignment(.trailing)
        } else if s.phase.isAirborne {
            Text(s.units.altitude(s.altitudeFt)).monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
        } else {
            Text(s.phase == .landed ? "Landed" : (s.phase == .lost ? "Lost" : "Wait")).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

struct Place: View {
    var code: String?
    var city: String?
    var side: HorizontalAlignment
    var body: some View {
        VStack(alignment: side, spacing: 0) {
            Text(code ?? "–").font(.title3.bold())
            Text(city ?? "").font(.caption2).foregroundColor(.secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }
}

struct RouteProgress: View {
    var s: FlightState
    var body: some View {
        if s.phase == .landed {
            ProgressView(value: 1).tint(Theme.teal)
        } else if let i = s.barInterval {
            ProgressView(timerInterval: i, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
                .tint(Theme.accent)
        } else if let p = s.progress {
            ProgressView(value: min(1, max(0, p))).tint(Theme.accent)
        }
    }
}

struct Numbers: View {
    var s: FlightState
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            if let eta = s.eta, eta > s.updatedAt {
                item("Arrives in", Text(timerInterval: s.updatedAt...eta, countsDown: true))
                item("Est. arrival", Text(eta, style: .time))
            }
            if s.phase.isAirborne || s.phase == .lost {
                item("Altitude", Text(s.units.altitude(s.altitudeFt)))
                item("Speed", Text(s.units.speed(s.speedKt)))
            }
        }
    }

    private func item(_ name: String, _ value: Text) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.caption2).foregroundColor(.secondary)
            value.font(.footnote.weight(.semibold)).monospacedDigit()
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LockScreen: View {
    var title: String
    var s: FlightState
    var stale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HeadingPlane(s: s)
                Text(title).font(.headline)
                if let a = s.aircraft { Text(a).font(.caption).foregroundColor(.secondary).lineLimit(1) }
                Spacer()
                Text(stale ? "Estimated" : s.phase.title).font(.caption.weight(.semibold))
                    .foregroundColor(s.phase == .landed ? Theme.teal : Theme.accent)
            }
            if s.originCode != nil {
                HStack(spacing: 12) {
                    Place(code: s.originCode, city: s.originCity, side: .leading).frame(width: 72, alignment: .leading)
                    RouteProgress(s: s)
                    Place(code: s.destCode, city: s.destCity, side: .trailing).frame(width: 72, alignment: .trailing)
                }
            }
            if s.phase == .waiting {
                Text("Tracking starts when a receiver sees the aircraft.").font(.footnote).foregroundColor(.secondary)
            } else {
                Numbers(s: s)
            }
        }
        .padding(16)
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
    }
}
