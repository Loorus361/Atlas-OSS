#if ATLAS_BETA
import SwiftUI

// Beobachtungen einer Runde in Papier (D18, D9, Rundenblatt). Jede Änderung speichert sofort über `GassiModel`
// (dieselben Bindungen und dieselbe Notiz-Speicherung wie `ObservationSections`). Nicht Erfasstes bleibt leer:
// Bewertung „Bewerten“, Station ohne Auswahl, Begleitung gestrichelt (unbekannt).

/// Lahmheit, Motivation, Stationen, Begleitung und Notiz als Papier-Karten.
struct DWalkObservationCards: View {
    @Environment(GassiModel.self) private var gassi
    let walk: GassiWalk
    var scoreStyle: DWalkScoreRow.Style = .compact

    var body: some View {
        VStack(spacing: 10) {
            DPaperCard {
                DWalkScoreRow(title: "Lahmheit", value: gassi.binding(walk, \.lameness), style: scoreStyle)
                PaperDivider()
                DWalkScoreRow(title: "Motivation", value: gassi.binding(walk, \.motivation), style: scoreStyle)
            }
            DPaperCard {
                DCheckpointRow(title: "Fahrstuhl", value: gassi.binding(walk, \.elevator))
                PaperDivider()
                DCheckpointRow(title: "Flur", value: gassi.binding(walk, \.hallway))
                PaperDivider()
                DCheckpointRow(title: "Hof", value: gassi.binding(walk, \.courtyard))
            }
            DCompanionChips(walk: walk)
            DWalkNoteCard(walk: walk)
        }
    }
}

/// Karte auf Papier mit Innenabstand für Zeilen (Eckenradius wie Bereichskarten).
struct DPaperCard<Content: View>: View {
    var horizontalPadding: CGFloat = 16
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 4)
            .background(Paper.card, in: .rect(cornerRadius: 22))
    }
}

/// Bewertung 1–7 in halben Schritten. Leer wirken − und + direkt von der Mitte 4 aus (3,5 bzw. 4,5), „Bewerten“
/// setzt 4 wie bisher (Rückmeldung Carlos 12.10.). Historische Zwischenwerte bleiben
/// ungerundet stehen, bis − oder + sie auf die nächste halbe Stufe rasten lässt. Antippen des Werts: „Offen lassen“.
struct DWalkScoreRow: View {
    enum Style {
        /// D18: Beschriftung links, „− Wert +“ rechts.
        case compact
        /// D9: Wert oben rechts, darunter − Regler +.
        case slider
    }

    let title: String
    @Binding var value: Double?
    var style: Style = .compact

    var body: some View {
        switch style {
        case .compact:
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    Text(title).foregroundStyle(Paper.ink)
                    Spacer(minLength: 8)
                    compactControls
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).foregroundStyle(Paper.ink)
                    compactControls
                }
            }
            .padding(.vertical, 4)
            .frame(minHeight: 52)
        case .slider:
            VStack(spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(title).foregroundStyle(Paper.ink)
                    Spacer(minLength: 8)
                    if value != nil { valueMenu(font: .title3.weight(.bold)) } else {
                        Text("—").font(.title3.weight(.bold)).foregroundStyle(Paper.secondary)
                            .accessibilityLabel("offen")
                    }
                }
                HStack(spacing: 8) {
                    step(-0.5, symbol: "minus", label: "\(title) verringern")
                    if let current = value {
                        Slider(value: Binding(get: { current }, set: { value = ($0 * 2).rounded() / 2 }), in: 1...7, step: 0.5)
                            .tint(PaperArea.rosie.color)
                            .accessibilityLabel(title)
                            .accessibilityValue(GassiText.score(current))
                    } else {
                        rateButton.frame(maxWidth: .infinity)
                    }
                    step(0.5, symbol: "plus", label: "\(title) erhöhen")
                }
                .frame(minHeight: 44)
            }
            .padding(.vertical, 8)
        }
    }

    private var compactControls: some View {
        HStack(spacing: 6) {
            step(-0.5, symbol: "minus", label: "\(title) verringern")
            Group {
                if value != nil { valueMenu(font: .title3.weight(.bold)) } else { rateButton }
            }
            .frame(minWidth: 84)
            step(0.5, symbol: "plus", label: "\(title) erhöhen")
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// Wert; Antippen bietet „Offen lassen“ an (wie das Kreuz der bisherigen Ansicht).
    private func valueMenu(font: Font) -> some View {
        Menu {
            Button("Offen lassen", systemImage: "xmark.circle") { value = nil }
        } label: {
            Text(GassiText.score(value)).font(font).monospacedDigit().foregroundStyle(Paper.ink)
                .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
        .accessibilityLabel("\(title) \(GassiText.score(value))")
        .accessibilityHint("Bewertung offen lassen")
    }

    private var rateButton: some View {
        Button { value = 4 } label: {
            Text("Bewerten").font(.subheadline).foregroundStyle(Paper.secondary)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44)
                .overlay(Capsule().strokeBorder(Paper.outline, style: StrokeStyle(lineWidth: 2, dash: [5, 4])))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) bewerten")
    }

    /// Halber Schritt; ohne Wert von der Mitte 4 aus, an den Grenzen gesperrt.
    private func step(_ delta: Double, symbol: String, label: String) -> some View {
        let next: Double? = min(7, max(1, (((value ?? 4) + delta) * 2).rounded() / 2))
        let enabled = next != value
        return Button { if let next { value = next } } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(Paper.ink)
                .frame(width: 44, height: 44).background(Paper.surface, in: .circle)
                .opacity(enabled ? 1 : 0.35)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

/// Station mit OK / Zögerlich / Schlecht rechts neben der Beschriftung; Tippen auf die Auswahl lässt sie offen.
struct DCheckpointRow: View {
    let title: String
    @Binding var value: GassiCheckpoint?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Text(title).foregroundStyle(Paper.ink)
                Spacer(minLength: 8)
                DSegmentedChoice(options: GassiCheckpoint.allCases, label: \.displayName, value: $value).fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(title).foregroundStyle(Paper.ink)
                DSegmentedChoice(options: GassiCheckpoint.allCases, label: \.displayName, value: $value, fills: true)
            }
        }
        .padding(.vertical, 4)
        .frame(minHeight: 52)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// Kapsel-Auswahl in Papier ohne vorbelegten Wert; Tippen auf die gewählte Option hebt die Auswahl auf.
struct DSegmentedChoice<Option: Hashable>: View {
    let options: [Option]
    let label: (Option) -> String
    @Binding var value: Option?
    /// Volle Breite (große Schrift, untereinander).
    var fills = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let selected = value == option
                Button { value = selected ? nil : option } label: {
                    Text(label(option))
                        .font(.subheadline.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Paper.ink : Paper.secondary)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: fills ? .infinity : nil, minHeight: 38)
                        .background {
                            if selected {
                                Capsule().fill(Paper.card).shadow(color: .black.opacity(0.1), radius: 1.5, y: 1)
                            }
                        }
                        // Tippfläche 44 pt hoch: der Abstand zum Kapselrand gehört zum Knopf.
                        .padding(.vertical, 3)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3)
        .background(Paper.surface, in: .capsule)
        .sensoryFeedback(.selection, trigger: value)
    }
}

/// Begleitung als Chips: gewählt in Tinte mit Haken, „Nein“ als helle Karte, unbekannt (ältere Runden) gestrichelt.
/// Tippen wechselt zwischen Ja und Nein; „Offen lassen“ über langes Drücken.
struct DCompanionChips: View {
    @Environment(GassiModel.self) private var gassi
    let walk: GassiWalk

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { chips; Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: 8) { chips }
        }
        // Der Chip wächst mit dem Haken, der Nachbar gleitet mit, statt zu springen (Rückmeldung Carlos 12.10.).
        // Am Wert statt an der Tipp-Handlung, weil die Runde erst nach dem Speichern neu gelesen wird.
        .animation(.snappy, value: walk.withIzzy)
        .animation(.snappy, value: walk.flag(.withOtherDog))
    }

    @ViewBuilder private var chips: some View {
        DCompanionChip(title: "Mit Izzy", value: gassi.binding(walk, \.withIzzy))
        DCompanionChip(title: "Mit anderem Hund", value: gassi.flagBinding(walk, .withOtherDog))
    }
}

struct DCompanionChip: View {
    let title: String
    @Binding var value: Bool?

    var body: some View {
        Button { value = !(value ?? false) } label: {
            capsule(selected: value == true).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if value != nil { Button("Offen lassen", systemImage: "questionmark.circle") { value = nil } }
        }
        .accessibilityLabel(title)
        .accessibilityValue(GassiText.yesNo(value).replacingOccurrences(of: "–", with: "offen"))
        .accessibilityAddTraits(value == true ? .isSelected : [])
        .accessibilityAction(named: "Offen lassen") { value = nil }
    }

    private func capsule(selected: Bool) -> some View {
        HStack(spacing: 6) {
            if selected { Image(systemName: "checkmark").font(.footnote.weight(.bold)) }
            Text(title).font(.subheadline.weight(selected ? .semibold : .regular))
        }
        .foregroundStyle(selected ? Paper.onInk : (value == nil ? Paper.secondary : Paper.ink))
        .padding(.leading, selected ? 12 : 16).padding(.trailing, 16)
        .frame(minHeight: 44)
        .background(selected ? Paper.ink : Paper.card, in: .capsule)
        .overlay {
            if value == nil {
                Capsule().strokeBorder(Paper.outline, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
        }
    }
}

/// Notiz zur Runde direkt im Feld; speichert nach kurzer Tipppause (`WalkNotesAutosave`).
struct DWalkNoteCard: View {
    let walk: GassiWalk
    @State private var notes = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "square.and.pencil").foregroundStyle(PaperArea.rosie.dark).accessibilityHidden(true)
            TextField("Notiz zur Runde", text: $notes, axis: .vertical)
                .lineLimit(1...8)
                .foregroundStyle(Paper.ink)
                .modifier(WalkNotesAutosave(walk: walk, notes: $notes))
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(minHeight: 52)
        .background(Paper.card, in: .rect(cornerRadius: 22))
    }
}

/// Kennzahlen nebeneinander (Strecke, Tempo, Pausen …); bei großer Schrift untereinander.
struct DWalkStatGrid: View {
    struct Item: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    let items: [Item]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 1) { ForEach(items) { cell($0, singleLine: true) } }
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 1) { ForEach(items) { cell($0, singleLine: false) } }
        }
        .background(Paper.line)
        .clipShape(.rect(cornerRadius: 18))
    }

    private func cell(_ item: Item, singleLine: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(item.label).font(.caption.weight(.semibold)).foregroundStyle(Paper.secondary)
            Text(item.value).font(.body.weight(.semibold)).foregroundStyle(Paper.ink).monospacedDigit()
                .contentTransition(.numericText())
                .fixedSize(horizontal: singleLine, vertical: !singleLine)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Paper.card)
        .accessibilityElement(children: .combine)
    }
}

/// Texte der Gassi-Ansichten von D.
enum DWalkText {
    /// „letzte Fütterung 16:55, 15 min vor Start“; unbekannt bleibt unbekannt, nie „keine“.
    static func feeding(_ walk: GassiWalk, feedings: [Date]?) -> String {
        switch GassiFeedingStatus.derive(start: walk.startedAt, feedings: feedings) {
        case .fed(let date, let interval): "letzte Fütterung \(DayKey.time(date)), \(GassiText.duration(interval)) vor Start"
        case .noneInWindow: "keine Fütterung in 24 Std. davor"
        case .unknown: "letzte Fütterung unbekannt"
        }
    }

    /// Pausen der Runde: „keine“ oder die Dauer.
    static func pauses(_ walk: GassiWalk, at now: Date) -> String {
        walk.pauses.isEmpty ? "keine" : GassiText.duration(walk.pauseDuration(at: now))
    }

    /// GPS-Zustand einer laufenden Runde mit Route, wenn er statt der Strecke gezeigt werden soll (wie Leiste und
    /// Stand-Band). Ohne Route `nil`; das zeigt jede Ansicht selbst an.
    @MainActor static func gpsNote(_ walk: GassiWalk, gps: GassiGPSState) -> String? {
        guard walk.isRunning, walk.routeRequested else { return nil }
        return walk.isPaused || gps == .recording ? nil : gps.title
    }
}
#endif
