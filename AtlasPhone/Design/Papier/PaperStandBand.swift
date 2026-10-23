import SwiftUI

/// Stand oben in der Bereichskarte (Entscheidung 5): höchstens drei Werte, flach auf der Kartenfläche und durch
/// Haarlinien getrennt (keine eingelegten Flächen, Rückmeldung Carlos 08.10.). Bei großer Schrift stehen die Werte
/// untereinander statt abgeschnitten nebeneinander.
struct PaperStandBand: View {
    struct Item: Identifiable {
        let label: String
        let value: String
        var action: (() -> Void)?
        /// Ziel des Tippens für VoiceOver, z. B. „Öffnet den Gassi-Verlauf“.
        var hint: String?
        var id: String { label }
    }

    let area: PaperArea
    let items: [Item]

    var body: some View {
        let shown = Array(items.prefix(3))
        VStack(spacing: 0) {
            PaperDivider()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Rectangle().fill(Paper.line).frame(width: 1).padding(.vertical, 12) }
                        cell(item, singleLine: true).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { PaperDivider().padding(.leading, 16) }
                        cell(item, singleLine: false).frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    @ViewBuilder private func cell(_ item: Item, singleLine: Bool) -> some View {
        let label = VStack(alignment: .leading, spacing: 1) {
            Text(item.label).font(.caption.weight(.semibold)).foregroundStyle(area.dark)
            Text(item.value).font(.footnote.weight(.bold)).foregroundStyle(Paper.ink).monospacedDigit()
                // Nebeneinander Idealbreite erzwingen, damit ViewThatFits bei Platzmangel auf untereinander wechselt.
                .fixedSize(horizontal: singleLine, vertical: !singleLine)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 8)
        .frame(minHeight: 52)
        if let action = item.action {
            Button(action: action) { label.contentShape(.rect) }.buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(item.hint ?? "")
        } else {
            label.accessibilityElement(children: .combine)
        }
    }
}
