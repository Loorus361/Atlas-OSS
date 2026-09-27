import AppIntents
import SwiftUI

// Ansichten der Live Activity. Liegen in Shared, damit die App sie in einer DEBUG-Prüfansicht zeigen kann;
// sie lesen nur den übergebenen Anzeigestand.

/// Sperrbildschirm: Zeit, Strecke, Pausen-/GPS-Hinweis, Pause/Weiter und Beenden.
struct GassiLockScreenContent: View {
    let walkID: UUID
    let state: GassiActivityAttributes.ContentState
    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                GassiSymbol(paused: state.isPaused)
                VStack(alignment: .leading, spacing: 0) {
                    GassiActivityTimer(state: state)
                        .font(.system(.title, design: .rounded, weight: .semibold))
                    GassiStatusLine(state: state)
                }
                Spacer(minLength: 8)
                GassiDistance(meters: state.distanceMeters)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
            }
            GassiActivityButtons(walkID: walkID, state: state)
        }
        .padding(16)
    }
}

struct GassiSymbol: View {
    let paused: Bool
    var body: some View {
        Image(systemName: paused ? "pause.fill" : "figure.walk")
            .font(.title3.weight(.semibold)).foregroundStyle(.green)
            .frame(width: 44, height: 44)
            .background(.green.opacity(0.18), in: .circle)
    }
}

struct GassiActivityTimer: View {
    let state: GassiActivityAttributes.ContentState
    var body: some View {
        // System-Timer der aktiven Zeit: läuft ohne App-Updates und steht während einer Pause.
        Text(timerInterval: (state.activeClockStart ?? state.startedAt)...Date.distantFuture,
             pauseTime: state.pausedAt, countsDown: false)
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
    }
}

/// „Pause“ bzw. GPS-Problem; bei normaler Aufzeichnung leer (keine Zustandsprosa).
struct GassiStatusLine: View {
    let state: GassiActivityAttributes.ContentState
    var body: some View {
        let parts = [state.isPaused ? "Pause" : nil,
                     state.gps == .recording || state.gps == .off ? nil : state.gps.title].compactMap { $0 }
        if !parts.isEmpty {
            Text(parts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct GassiDistance: View {
    let meters: Double?
    var body: some View {
        Group {
            if let meters {
                Text((meters / 1000).formatted(.number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(1))) + " km")
            } else {
                Text("– km")
            }
        }
        .monospacedDigit()
    }
}

struct GassiActivityButtons: View {
    let walkID: UUID
    let state: GassiActivityAttributes.ContentState
    var body: some View {
        HStack(spacing: 10) {
            Button(intent: SetGassiPausedIntent(walkID: walkID, token: state.actionToken, paused: !state.isPaused)) {
                Label(state.isPaused ? "Weiter" : "Pause", systemImage: state.isPaused ? "play.fill" : "pause.fill")
                    .frame(maxWidth: .infinity).foregroundStyle(.primary)
            }
            .tint(.gray)
            Button(intent: FinishGassiIntent(walkID: walkID, token: state.actionToken)) {
                Label("Beenden", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .tint(.red)
        }
        .buttonStyle(.bordered)
        .font(.subheadline.weight(.semibold))
    }
}
