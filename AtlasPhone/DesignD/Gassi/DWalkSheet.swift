import SwiftUI

/// Blatt einer Runde in D (`DSheet.walk`): laufende Runde → Detail (D18), beendete → Rundenblatt. Wird die Runde
/// währenddessen beendet (Leiste, Live Activity, Schalter), wechselt das Blatt selbst zum Rundenblatt.
struct DWalkSheet: View {
    @Environment(GassiModel.self) private var gassi
    let walkID: UUID

    var body: some View {
        Group {
            if let walk = gassi.walks.first(where: { $0.id == walkID }) {
                if walk.isRunning { DRunningWalkView(walk: walk) } else { DFinishedWalkView(walk: walk) }
            } else {
                DWalkMissingView()
            }
        }
        .presentationBackground(Paper.background)
        .tint(Paper.ink)
    }
}

/// Runde gelöscht oder (noch) nicht vorhanden.
struct DWalkMissingView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ContentUnavailableView("Runde nicht mehr vorhanden", systemImage: "figure.walk")
                .foregroundStyle(Paper.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Paper.background)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "chevron.down") { dismiss() } }
                }
        }
    }
}

/// Pause/Fortsetzen, Beenden und Laufzeit (D3): in der Leiste unten und im Detail der laufenden Runde.
/// Beenden öffnet danach das Bewertungsblatt (D9). Mit `onOpen` öffnet Tippen auf die Zeit die Runde.
struct DWalkControlBar: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(DNavigation.self) private var nav
    let walk: GassiWalk
    var onOpen: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            Button { walk.isPaused ? gassi.resume() : gassi.pause() } label: {
                Image(systemName: walk.isPaused ? "play.fill" : "pause.fill").font(.subheadline.weight(.bold))
                    .foregroundStyle(Paper.ink)
                    .frame(width: 44, height: 44).background(Paper.surface, in: .circle)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(walk.isPaused ? "Fortsetzen" : "Pause")
            Button {
                let id = walk.id
                gassi.finish()
                if gassi.running == nil { nav.present(.rating(id)) }
            } label: {
                Image(systemName: "stop.fill").font(.subheadline).foregroundStyle(Paper.onInk)
                    .frame(width: 44, height: 44).background(Paper.ink, in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Gassi beenden")
            if let onOpen {
                Button(action: onOpen) { clock.contentShape(.rect) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(walk.isPaused ? "Runde pausiert, öffnen" : "Laufende Runde öffnen")
            } else {
                clock.accessibilityElement(children: .combine)
            }
        }
        .padding(.leading, 7).padding(.trailing, 18)
        .frame(height: 58)
        .glassEffect(.regular.tint(Paper.card.opacity(0.6)), in: .capsule)
    }

    private var clock: some View {
        VStack(alignment: .trailing, spacing: 0) {
            if walk.isPaused {
                Text("Pause").font(.caption.weight(.semibold)).foregroundStyle(Paper.secondary)
            }
            Text(timerInterval: walk.activeClockStart...Date.distantFuture, pauseTime: walk.openPauseStart,
                 countsDown: false)
                .font(.title2.weight(.bold)).monospacedDigit().foregroundStyle(Paper.ink).lineLimit(1)
                // Lange Laufzeiten bei großer Schrift verkleinern statt abschneiden.
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
    }
}
