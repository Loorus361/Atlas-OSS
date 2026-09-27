import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Laufende Gassirunde auf Sperrbildschirm und Dynamic Island: Zeit, Strecke, Pausenzustand;
/// GPS nur, wenn es nicht aufzeichnet. Knöpfe Pause/Weiter und Beenden laufen im App-Prozess.
struct GassiLiveActivityView: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GassiActivityAttributes.self) { context in
            GassiLockScreenContent(walkID: context.attributes.walkID, state: context.state)
                .activitySystemActionForegroundColor(.green)
                // Durchscheinend wie Mitteilungen statt tiefschwarzer Fläche.
                .activityBackgroundTint(.black.opacity(0.25))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    GassiSymbol(paused: context.state.isPaused).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 0) {
                        GassiActivityTimer(start: context.state.startedAt)
                            .font(.system(.title2, design: .rounded, weight: .semibold))
                        GassiStatusLine(state: context.state)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    GassiDistance(meters: context.state.distanceMeters)
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .padding(.trailing, 4).frame(maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    GassiActivityButtons(walkID: context.attributes.walkID, state: context.state).padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: context.state.isPaused ? "pause.fill" : "figure.walk").foregroundStyle(.green)
            } compactTrailing: {
                GassiActivityTimer(start: context.state.startedAt)
                    .frame(maxWidth: 64).foregroundStyle(.green)
            } minimal: {
                Image(systemName: context.state.isPaused ? "pause.fill" : "figure.walk").foregroundStyle(.green)
            }
            .keylineTint(.green)
        }
    }
}
