import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct GassiLiveActivityView: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GassiActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "figure.walk").foregroundStyle(.green)
                    GassiActivityTimer(start: context.state.startedAt).font(.largeTitle)
                    Spacer(minLength: 8)
                    GassiActivityMetrics(state: context.state)
                }
                GassiActivityButtons(walkID: context.attributes.walkID, state: context.state)
            }
            .padding()
            .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Gassi", systemImage: "figure.walk").foregroundStyle(.green)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    GassiActivityMetrics(state: context.state)
                }
                DynamicIslandExpandedRegion(.center) {
                    GassiActivityTimer(start: context.state.startedAt).font(.title2)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    GassiActivityButtons(walkID: context.attributes.walkID, state: context.state)
                }
            } compactLeading: {
                Image(systemName: "figure.walk").foregroundStyle(.green)
            } compactTrailing: {
                GassiActivityTimer(start: context.state.startedAt).frame(width: 54)
            } minimal: {
                Image(systemName: "figure.walk").foregroundStyle(.green)
            }
            .keylineTint(.green)
        }
    }
}

private struct GassiActivityTimer: View {
    let start: Date
    var body: some View {
        // System-Timer: Gesamtzeit läuft auch während manueller Pausen ohne App-Updates weiter.
        Text(timerInterval: start...Date.distantFuture, countsDown: false)
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
    }
}

private struct GassiActivityMetrics: View {
    let state: GassiActivityAttributes.ContentState
    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            if let distance = state.distanceMeters {
                Text(Measurement(value: distance, unit: UnitLength.meters), format: .measurement(width: .abbreviated, usage: .road))
            } else { Text("–") }
            Text(state.isPaused ? "Pausiert" : "Unterwegs")
            Text(state.gps.title).foregroundStyle(.secondary)
        }
        .font(.caption)
    }
}

private struct GassiActivityButtons: View {
    let walkID: UUID
    let state: GassiActivityAttributes.ContentState
    var body: some View {
        HStack {
            Button(intent: SetGassiPausedIntent(walkID: walkID, token: state.actionToken, paused: !state.isPaused)) {
                Label(state.isPaused ? "Weiter" : "Pause", systemImage: state.isPaused ? "play.fill" : "pause.fill")
            }
            Spacer()
            Button(intent: FinishGassiIntent(walkID: walkID, token: state.actionToken)) {
                Label("Beenden", systemImage: "stop.fill")
            }
        }
        .buttonStyle(.bordered)
    }
}
