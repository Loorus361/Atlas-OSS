import SwiftUI

/// Minus/Plus-Paar im Aussehen des System-Steppers: Tippen ändert um `coarse`,
/// Halten zählt in `fine`-Schritten langsam weiter (mit haptischem Signal je Schritt).
/// Das Loslassen nach einem langen Druck löst keinen zusätzlichen groben Schritt aus.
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
        HoldableSegment(symbol: symbol, tap: { step(tap) }, hold: { step(hold) })
            .frame(width: 47, height: 32)
    }
}

/// Tippen löst `tap` aus. Langes Drücken (0,5 s) löst `hold` aus und wiederholt es alle 0,3 s, solange der
/// Finger liegt; Loslassen, Wegziehen oder Abbruch stoppt das Zählen.
/// UIKit statt SwiftUI-Gesten: Button und Langdruck konkurrierten in der Form-Liste und verschluckten
/// Tipps oder blieben hängen. Hier bricht der erkannte Langdruck die Berührung des Buttons ab
/// (`cancelsTouchesInView`), das Loslassen danach löst also keinen Tipp mehr aus.
private struct HoldableSegment: UIViewRepresentable {
    let symbol: String
    let tap: () -> Void
    let hold: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(textStyle: .body)
            .applying(UIImage.SymbolConfiguration(weight: .medium)))
        config.baseForegroundColor = .label
        config.background.cornerRadius = 0
        let button = UIButton(configuration: config)
        button.configurationUpdateHandler = { button in
            button.configuration?.background.backgroundColor = button.isHighlighted ? .systemFill : .clear
        }
        let coordinator = context.coordinator
        button.addAction(UIAction { _ in coordinator.tap() }, for: .primaryActionTriggered)
        let press = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.longPress(_:)))
        press.minimumPressDuration = 0.5
        press.allowableMovement = 24
        button.addGestureRecognizer(press)
        coordinator.feedback = UISelectionFeedbackGenerator(view: button)
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        context.coordinator.tap = tap
        context.coordinator.hold = hold
    }

    static func dismantleUIView(_ button: UIButton, coordinator: Coordinator) { coordinator.stop() }

    @MainActor final class Coordinator: NSObject {
        var tap: () -> Void = {}
        var hold: () -> Void = {}
        var feedback: UISelectionFeedbackGenerator?
        private var repeating: Task<Void, Never>?

        @objc func longPress(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began:
                step()
                repeating = Task { [weak self] in
                    while true {
                        try? await Task.sleep(for: .milliseconds(300))
                        guard !Task.isCancelled else { return }
                        self?.step()
                    }
                }
            case .ended, .cancelled, .failed: stop()
            default: break
            }
        }

        func stop() {
            repeating?.cancel()
            repeating = nil
        }

        private func step() {
            feedback?.selectionChanged()
            hold()
        }
    }
}
