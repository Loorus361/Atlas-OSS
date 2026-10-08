#if ATLAS_BETA
import SwiftUI

/// Zeile nach Entscheidung 4 von Entwurf D: Bedienelement links (linker Daumen), Titel und Untertitel, Status rechts.
/// Leerer Kreis = ein Tipp erledigt; Plus in hellem Bereichston = öffnet ein Blatt.
struct PaperRow: View {
    enum Control {
        /// Kreis zum Abhaken; `done` zeigt den grünen Haken (erneutes Tippen nimmt zurück).
        case check(done: Bool, label: String, action: () -> Void)
        /// Plus im hellen Bereichston, öffnet ein Blatt.
        case plus(PaperArea, label: String, action: () -> Void)
        /// Symbol im hellen Bereichston ohne eigene Handlung (z. B. vorgemerkt).
        case symbol(String, PaperArea)
        /// Erledigt ohne Handlung am Kreis (z. B. Fütterung; Korrektur über das Öffnen der Zeile).
        case doneMark
    }

    enum Status { case normal, overdue, running }

    let control: Control
    let title: String
    var subtitle: String?
    var trailing: String?
    var status: Status = .normal
    /// Tippen auf Titel und Status (z. B. Korrektur oder Aufgabe öffnen).
    var onOpen: (() -> Void)?

    private var done: Bool {
        switch control {
        case .check(let done, _, _): done
        case .doneMark: true
        default: false
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            controlView
            if let onOpen {
                Button(action: onOpen) { content.frame(minHeight: 44).contentShape(.rect) }.buttonStyle(.plain)
            } else {
                content
            }
        }
        .padding(.leading, 8).padding(.trailing, 16).padding(.vertical, 8)
        .frame(minHeight: 60)
    }

    @ViewBuilder private var controlView: some View {
        switch control {
        case .check(let done, let label, let action):
            Button(action: action) { circle(done: done).frame(width: 44, height: 44).contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
        case .doneMark:
            circle(done: true).frame(width: 44, height: 44).accessibilityHidden(true)
        case .plus(let area, let label, let action):
            Button(action: action) {
                Image(systemName: "plus").font(.body.weight(.bold)).foregroundStyle(area.dark)
                    .frame(width: 44, height: 44).background(area.light, in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
        case .symbol(let name, let area):
            Image(systemName: name).font(.body.weight(.medium)).foregroundStyle(area.dark)
                .frame(width: 44, height: 44).background(area.light, in: .circle)
                .accessibilityHidden(true)
        }
    }

    private func circle(done: Bool) -> some View {
        ZStack {
            if done {
                Circle().fill(Paper.running)
                Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Paper.onInk)
            } else {
                Circle().strokeBorder(Paper.outline, lineWidth: 2)
            }
        }
        .frame(width: 28, height: 28)
    }

    private var content: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).foregroundStyle(done ? Paper.secondary : Paper.ink)
                if let subtitle {
                    Text(subtitle).font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let trailing {
                Text(trailing).font(.subheadline.weight(status == .normal ? .regular : .semibold))
                    .foregroundStyle(trailingColor).monospacedDigit().multilineTextAlignment(.trailing)
            }
        }
    }

    private var trailingColor: Color {
        switch status {
        case .normal: Paper.secondary
        case .overdue: Paper.overdue
        case .running: Paper.running
        }
    }
}

/// Leise, einklappbare Zeile für „Später“ und „Erledigt“ am Ende einer Bereichskarte.
struct PaperDisclosureRow: View {
    let title: String
    let summary: String
    let count: Int
    let symbol: String
    @Binding var expanded: Bool

    var body: some View {
        Button { withAnimation(.snappy) { expanded.toggle() } } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.title3).foregroundStyle(Paper.outline).frame(width: 44)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline).foregroundStyle(Paper.secondary)
                    if !expanded, !summary.isEmpty {
                        Text(summary).font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(count)").font(.subheadline).foregroundStyle(Paper.secondary).monospacedDigit()
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.footnote.weight(.bold)).foregroundStyle(Paper.outline)
            }
            .padding(.leading, 8).padding(.trailing, 14).padding(.vertical, 8)
            .frame(minHeight: 52)
            .background(Paper.quiet)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(expanded ? "ausgeklappt" : "eingeklappt")
    }
}

/// Dünne Trennlinie zwischen Zeilen einer Karte.
struct PaperDivider: View {
    var color: Color = Paper.line
    var body: some View { Rectangle().fill(color).frame(height: 1) }
}
#endif
