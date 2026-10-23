import Foundation

/// Eintragsart für den Filter im Verlauf (#105). Fasst technische Fälle aus `DHistoryEntry.Kind` zu Arten zusammen,
/// wie man sie im Alltag sucht (z. B. Fütterung = gegebene und vorgemerkte Fütterungen). Jede Art gehört zu einem
/// Bereich; Notizen gibt es in allen Bereichen.
enum DHistoryKindFilter: String, CaseIterable, Identifiable, Hashable {
    case feeding, medication, walk, care, rosieWeight, intake, privateWeight, note
    var id: Self { self }

    /// Bereich der Art; `nil` = in jedem Bereich (Notizen).
    var area: PaperArea? {
        switch self {
        case .feeding, .medication, .walk, .care, .rosieWeight: .rosie
        case .intake, .privateWeight: .privat
        case .note: nil
        }
    }

    /// Name im Filter. Ohne Bereich (ganzer Verlauf, alle Bereiche) tragen die beiden Gewichte ihren Bereich.
    func title(in area: PaperArea?) -> String {
        switch self {
        case .feeding: "Fütterung"
        case .medication: "Medikamente"
        case .walk: "Gassi"
        case .care: "Pflege"
        case .rosieWeight: area == nil ? "Gewicht (Rosie)" : "Gewicht"
        case .intake: "Einnahmen"
        case .privateWeight: area == nil ? "Gewicht (Privat)" : "Gewicht"
        case .note: "Notizen"
        }
    }

    /// Leerer Verlauf mit dieser Art; Notizen nennen den gewählten Bereich.
    func emptyText(in area: PaperArea?) -> String {
        let text = switch self {
        case .feeding: "Noch keine Fütterungen"
        case .medication: "Noch keine Medikamentengaben"
        case .walk: "Noch keine Gassi-Runden"
        case .care: "Noch keine Pflege-Einträge"
        case .rosieWeight, .privateWeight: "Noch keine Gewichte"
        case .intake: "Noch keine Einnahmen"
        case .note: "Noch keine Notizen"
        }
        guard self.area == nil, let area else { return text }
        return "\(text) im Bereich \(area.title)"
    }

    /// Anzahl an einem Tag (Kopf des Tages bei aktivem Filter), z. B. „3 Runden“.
    func countText(_ count: Int) -> String {
        switch self {
        case .walk: count == 1 ? "1 Runde" : "\(count) Runden"
        default: count == 1 ? "1 Eintrag" : "\(count) Einträge"
        }
    }

    /// Arten, die zum Bereich passen; `nil` = ganzer Verlauf ohne Bereich, alle Arten.
    static func available(in area: PaperArea?) -> [Self] {
        allCases.filter { area == nil || $0.area == nil || $0.area == area }
    }
}

extension DHistoryEntry {
    /// Art im Filter. Bewusst ohne `default`: Eine neue Eintragsart muss hier einer Art zugeordnet werden.
    /// Gewichte, die Pflegeaufgaben erledigt haben, zählen zum Gewicht (sie stehen dort im Verlauf).
    var filterKind: DHistoryKindFilter {
        switch kind {
        case .meal, .scheduledFeeding: .feeding
        case .dose: .medication
        case .walk: .walk
        case .care: .care
        case .rosieWeight, .rosieTarget: .rosieWeight
        case .intake: .intake
        case .privateWeight, .privateTarget: .privateWeight
        case .note: .note
        }
    }
}

extension DHistorySources {
    /// Einträge nach Bereich und Art; `nil` = ohne diesen Filter. Notizen ohne bekannten Bereich passen zu keinem
    /// Bereich, erscheinen also nur ohne Bereichsfilter.
    static func filtered(_ entries: [DHistoryEntry], area: PaperArea?, kind: DHistoryKindFilter?) -> [DHistoryEntry] {
        entries.filter { entry in
            (area.map { entry.area == $0 } ?? true) && (kind.map { entry.filterKind == $0 } ?? true)
        }
    }
}
