import SwiftUI
import UIKit

/// Tippen löst `tap` aus. Langes Drücken (0,5 s) löst `hold` aus und wiederholt es alle 0,3 s, solange der
/// Finger liegt; Loslassen, Wegziehen oder Abbruch stoppt das Zählen.
/// UIKit statt SwiftUI-Gesten: Button und Langdruck konkurrierten in der Form-Liste und verschluckten
/// Tipps oder blieben hängen. Hier bricht der erkannte Langdruck die Berührung des Buttons ab
/// (`cancelsTouchesInView`), das Loslassen danach löst also keinen Tipp mehr aus.
struct HoldableSegment: UIViewRepresentable {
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
