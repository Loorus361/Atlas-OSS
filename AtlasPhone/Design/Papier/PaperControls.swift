#if ATLAS_BETA
import SwiftUI

/// „− | +“ als eine Kapsel rechts neben der Menge (Entscheidung 14). Verhalten wie `CoarseFineStepper`:
/// Tippen ändert um `coarse`, Halten zählt in `fine`-Schritten weiter.
struct PaperStepperCapsule: View {
    let label: String
    var coarse: Double = 5
    var fine: Double = 1
    let step: (Double) -> Void

    var body: some View {
        HStack(spacing: 0) {
            HoldableSegment(symbol: "minus", tap: { step(-coarse) }, hold: { step(-fine) }).frame(width: 52, height: 44)
            Rectangle().fill(Paper.outline.opacity(0.4)).frame(width: 1, height: 20)
            HoldableSegment(symbol: "plus", tap: { step(coarse) }, hold: { step(fine) }).frame(width: 52, height: 44)
        }
        .background(Paper.surface)
        .clipShape(.capsule)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(coarse)
            case .decrement: step(-coarse)
            @unknown default: break
            }
        }
    }
}

/// Hauptknopf eines Blatts in Tinte (Entscheidung 16), volle Breite.
struct PaperPrimaryButton: View {
    let title: String
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).foregroundStyle(Paper.onInk)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Paper.ink.opacity(disabled ? 0.35 : 1), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}
#endif
