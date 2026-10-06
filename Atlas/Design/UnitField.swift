import SwiftUI

/// Formularzeile mit Zahleneingabe und nachgestellter Einheit („78,4 kg“). Die Einheit steht neben dem Feld,
/// nicht darüber, damit Platzhalter und Eingabe nie überlagert werden.
struct UnitField: View {
    let title: String
    @Binding var text: String
    var prompt: String?
    let unit: String?

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, text: $text, prompt: prompt.map { Text($0) })
                    .labelsHidden().multilineTextAlignment(.trailing).monospacedDigit()
                if let unit { Text(unit).foregroundStyle(Palette.muted) }
            }
        }
    }
}
