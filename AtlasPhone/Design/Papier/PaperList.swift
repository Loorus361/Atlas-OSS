#if ATLAS_BETA
import SwiftUI

// Listen in Papier (Unterseiten von Entwurf D): Papier-Hintergrund, Zeilen auf Kartenfarbe, Tinte statt Akzentblau.

extension View {
    /// Papier-Hintergrund für eine `List`/`Form`; Zeilen setzen `paperRow()`.
    func paperList() -> some View {
        scrollContentBackground(.hidden)
            .background(Paper.background)
            .foregroundStyle(Paper.ink)
            .tint(Paper.ink)
    }

    /// Zeile einer Papier-Liste auf Kartenfarbe.
    func paperRow() -> some View { listRowBackground(Paper.card) }
}

/// Zeile mit Titel links, Wert rechts und Pfeil (öffnet eine Seite). Bei großer Schrift steht der Wert darunter.
struct PaperLinkRow: View {
    let title: String
    var value: String?
    var symbol: String?
    var symbolColor: Color = Paper.secondary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let symbol {
                    Image(systemName: symbol).font(.body).foregroundStyle(symbolColor).frame(width: 24)
                        .accessibilityHidden(true)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        Text(title).foregroundStyle(Paper.ink).fixedSize()
                        Spacer(minLength: 8)
                        if let value {
                            Text(value).foregroundStyle(Paper.secondary).monospacedDigit().multilineTextAlignment(.trailing)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).foregroundStyle(Paper.ink).fixedSize(horizontal: false, vertical: true)
                        if let value {
                            Text(value).font(.subheadline).foregroundStyle(Paper.secondary).monospacedDigit()
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Paper.arrow)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
#endif
