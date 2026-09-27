import SwiftUI

/// Minus/Plus-Paar im Aussehen des System-Steppers: Tippen ändert um `coarse`,
/// langes Drücken einmalig um `fine` (mit kurzem haptischem Signal).
/// Anders als `Stepper` zählt Halten nicht fortlaufend weiter, und das Loslassen
/// nach einem langen Druck löst keinen zusätzlichen groben Schritt aus.
struct CoarseFineStepper: View {
    let label: String
    var coarse: Double = 5
    var fine: Double = 1
    let step: (Double) -> Void

    var body: some View {
        HStack(spacing: 0) {
            segment("minus", tap: -coarse, hold: -fine)
            Rectangle().fill(Color(uiColor: .separator)).frame(width: 1, height: 18)
            segment("plus", tap: coarse, hold: fine)
        }
        .background(Color(uiColor: .tertiarySystemFill))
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
        .accessibilityAction(named: "Um \(fine.formatted()) erhöhen") { step(fine) }
        .accessibilityAction(named: "Um \(fine.formatted()) verringern") { step(-fine) }
    }

    private func segment(_ symbol: String, tap: Double, hold: Double) -> some View {
        Button { step(tap) } label: {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .frame(width: 47, height: 32)
        }
        .buttonStyle(HoldableSegmentStyle(hold: { step(hold) }))
    }
}

/// Tippen löst die Button-Aktion aus, langes Drücken stattdessen `hold`.
/// Beide Gesten sind exklusiv: Erst wenn der lange Druck scheitert (vorzeitig losgelassen),
/// kann der Tipp zählen; ist er erkannt, zählt das Loslassen nicht mehr.
private struct HoldableSegmentStyle: PrimitiveButtonStyle {
    let hold: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        HoldableSegment(configuration: configuration, hold: hold)
    }
}

private struct HoldableSegment: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let hold: () -> Void
    @GestureState private var pressing = false
    @State private var holds = 0

    var body: some View {
        configuration.label
            .foregroundStyle(.primary)
            .background(Color(uiColor: .systemFill).opacity(pressing ? 1 : 0))
            .contentShape(.rect)
            .gesture(
                LongPressGesture()
                    .updating($pressing) { current, state, _ in state = current }
                    .onEnded { _ in
                        holds += 1
                        hold()
                    }
                    .exclusively(before: TapGesture().onEnded { configuration.trigger() })
            )
            .sensoryFeedback(.impact(weight: .light), trigger: holds)
    }
}
