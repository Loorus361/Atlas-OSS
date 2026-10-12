#if ATLAS_BETA
import SwiftUI

/// Leiste unten (Entscheidung 2): Gassi · Erfassen · Suche. Seiten mit eigener Fläche unten blenden sie aus
/// (`dHidesBottomBar`). Bei laufender Runde wie D3: Pause, Beenden, Zeit; Tippen auf die Zeit öffnet die Runde. Der Zustand liegt in `GassiModel`, nicht hier.
struct DBottomBar: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(DNavigation.self) private var nav

    /// Bei eingeblendeter Tastatur (z. B. Suche in Notizen, Anmeldung) tritt die Leiste zurück, statt über ihr zu stehen.
    @State private var keyboardShown = false

    var body: some View {
        Group {
            if !nav.hidesBottomBar && !keyboardShown { bar }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardShown = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardShown = false }
    }

    private var bar: some View {
        HStack(spacing: 10) {
            if let walk = gassi.running {
                runningCapsule(walk)
                captureButton(compact: true)
            } else {
                startButton
                captureButton(compact: false)
            }
            searchButton
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 4)
        // Sehr große Schrift: Die Leiste bleibt einzeilig und lesbar statt umzubrechen.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// Gassi als runder Play-Knopf ohne Beschriftung, damit „Erfassen“ mehr Platz hat (Rückmeldung Carlos 08.10.).
    private var startButton: some View {
        Button { gassi.start() } label: {
            Image(systemName: "play.fill").font(.title3).foregroundStyle(.white)
                .frame(width: 46, height: 46).background(Paper.running, in: .circle)
                .frame(width: 58, height: 58)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(Paper.card.opacity(0.6)).interactive(), in: .circle)
        .accessibilityLabel("Gassi starten")
    }

    private func captureButton(compact: Bool) -> some View {
        Button { nav.present(.capture) } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.body.weight(.bold))
                if !compact { Text("Erfassen").font(.body.weight(.semibold)).lineLimit(1) }
            }
            .foregroundStyle(Paper.onInk)
            .frame(maxWidth: compact ? 58 : .infinity)
            .frame(width: compact ? 58 : nil, height: 58)
            .background(Paper.ink, in: .capsule)
            .shadow(color: .black.opacity(0.2), radius: 14, y: 8)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Erfassen")
    }

    private var searchButton: some View {
        Button { nav.push(.search) } label: {
            Image(systemName: "magnifyingglass").font(.title3).foregroundStyle(Paper.ink)
                .frame(width: 58, height: 58).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(Paper.card.opacity(0.6)).interactive(), in: .circle)
        .accessibilityLabel("Suche, Verlauf, Notizen")
    }

    private func runningCapsule(_ walk: GassiWalk) -> some View {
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
            Button { nav.present(.walk(walk.id)) } label: {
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
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(walk.isPaused ? "Runde pausiert, öffnen" : "Laufende Runde öffnen")
        }
        .padding(.leading, 7).padding(.trailing, 18)
        .frame(height: 58)
        .glassEffect(.regular.tint(Paper.card.opacity(0.6)), in: .capsule)
    }
}
#endif
