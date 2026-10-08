#if ATLAS_BETA
import SwiftUI

// Bausteine für Blätter in Papier (Entwurf D, Erfassen D2/D7/D13/D14/D17): Rahmen mit Kopf und Hauptknopf, Karten-
// gruppen, Zeilen mit Beschriftung links und Auswahl rechts (Entscheidung 4), Umschalter in einer Spur und Chips.

extension Paper {
    /// Spur hinter Umschaltern und Fortschrittsbalken (Entwurf: `spur`). Dunkel vorläufig abgeleitet.
    static let track = dynamic(0xE3DCCD, dark: 0x332F29)
    /// Gewählter Abschnitt in der Spur. Hell = Karte; dunkel heller als die Spur (vorläufig).
    static let trackSelected = dynamic(0xFBF9F4, dark: 0x4A443B)
}

/// Rahmen eines Blatts in Papier: Kopf mit Bereich · Art und Titel, Schließen rechts, Inhalt scrollbar, Hauptknopf in
/// Tinte unten (über der Tastatur). Ohne `NavigationStack`; Datums- und Auswahlmenüs funktionieren ohne.
struct PaperSheet<Content: View, Bottom: View>: View {
    /// Kleine Zeile über dem Titel, z. B. „Rosie · Fütterung“.
    let kicker: String?
    let title: String
    var closeLabel = "Schließen"
    var background: Color = Paper.background
    @ViewBuilder let content: Content
    @ViewBuilder let bottom: Bottom
    @Environment(\.dismiss) private var dismiss

    init(kicker: String?, title: String, closeLabel: String = "Schließen", background: Color = Paper.background,
         @ViewBuilder content: () -> Content, @ViewBuilder bottom: () -> Bottom) {
        self.kicker = kicker; self.title = title; self.closeLabel = closeLabel; self.background = background
        self.content = content(); self.bottom = bottom()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                content
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottom
                .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 8)
                .background(background.opacity(0.96))
        }
        .foregroundStyle(Paper.ink)
        .tint(Paper.ink)
        .presentationBackground(background)
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                if let kicker {
                    Text(kicker).font(.footnote.weight(.semibold)).foregroundStyle(Paper.secondary)
                }
                Text(title).font(.title.weight(.bold)).foregroundStyle(Paper.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            PaperCloseButton(label: closeLabel) { dismiss() }
        }
    }
}

/// Runder Schließen-Knopf (44 pt) wie im Entwurf.
struct PaperCloseButton: View {
    var label = "Schließen"
    var fill: Color = Paper.card
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.body.weight(.semibold)).foregroundStyle(Paper.secondary)
                .frame(width: 44, height: 44).background(fill, in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Karte mit Zeilen; Trennlinien setzt der Inhalt (`PaperDivider().padding(.leading, 16)`).
struct PaperGroup<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Paper.card, in: .rect(cornerRadius: 22))
    }
}

/// Zeile mit Beschriftung links und Wert oder Auswahl rechts. Bei großer Schrift steht die Auswahl darunter.
struct PaperFieldRow<Trailing: View>: View {
    let label: String
    var labelColor: Color = Paper.ink
    let trailing: () -> Trailing

    init(_ label: String, labelColor: Color = Paper.ink, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.label = label; self.labelColor = labelColor; self.trailing = trailing
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(label).foregroundStyle(labelColor).fixedSize()
                Spacer(minLength: 8)
                trailing()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(label).foregroundStyle(labelColor).fixedSize(horizontal: false, vertical: true)
                trailing()
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
        .frame(minHeight: 52)
    }
}

/// Wert rechts in einer `PaperFieldRow`.
struct PaperValueText: View {
    let text: String
    var body: some View {
        Text(text).font(.body.weight(.semibold)).monospacedDigit().multilineTextAlignment(.trailing)
    }
}

/// Umschalter in einer Spur (z. B. „Jetzt | Automatisch um …“, „Rosie allein | Auf dem Arm“).
struct PaperSegments<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, title: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let selected = option.value == selection
                Button { withAnimation(.snappy) { selection = option.value } } label: {
                    Text(option.title)
                        .font(.subheadline.weight(selected ? .semibold : .regular))
                        .foregroundStyle(Paper.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background {
                            if selected {
                                Capsule().fill(Paper.trackSelected).shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .frame(minHeight: 44)
        .background(Paper.track, in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// Chip (44 pt hoch): gewählt in Bereichsfarbe bzw. Tinte, sonst neutrale Fläche.
struct PaperChip: View {
    let title: String
    var detail: String?
    var selected = false
    var selectedFill: Color = Paper.ink
    var selectedText: Color = Paper.onInk
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(.subheadline.weight(selected ? .semibold : .regular))
                if let detail { Text(detail).font(.subheadline).monospacedDigit().opacity(0.8) }
            }
            .foregroundStyle(selected ? selectedText : Paper.ink)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(selected ? selectedFill : Paper.surface, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Zurückhaltende, zerstörende Handlung am Ende eines Blatts (z. B. „Eintrag entfernen“), als eigene Karte.
struct PaperDestructiveButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).foregroundStyle(Paper.overdue)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .padding(.horizontal, 16)
                .background(Paper.card, in: .rect(cornerRadius: 22))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Hinweiszeile unter einer Karte; `warning` in Rostrot.
struct PaperFootnote: View {
    let text: String
    var warning = false
    init(_ text: String, warning: Bool = false) { self.text = text; self.warning = warning }
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(warning ? Paper.overdue : Paper.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 6)
    }
}
#endif
