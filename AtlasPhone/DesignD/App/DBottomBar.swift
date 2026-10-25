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
                DWalkControlBar(walk: walk) { nav.present(.walk(walk.id)) }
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
}
