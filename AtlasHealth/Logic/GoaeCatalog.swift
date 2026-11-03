import Foundation

/// Gebührenrahmen einer GOÄ-Ziffer (§ 5 GOÄ und Abschnitt A der Anlage).
enum GoaeRate: String, Codable, Sendable {
    /// 1,0 bis 3,5; ohne besondere Begründung bis 2,3.
    case standard
    /// 1,0 bis 2,5; ohne besondere Begründung bis 1,8 (Abschnitte A, E, O).
    case reduced
    /// 1,0 bis 1,3; ohne besondere Begründung bis 1,15 (Labor, Nummer 437).
    case lab
    /// Nur der einfache Satz (viele Zuschläge).
    case single

    var regularFactor: Decimal {
        switch self {
        case .standard: Decimal(string: "2.3")!
        case .reduced: Decimal(string: "1.8")!
        case .lab: Decimal(string: "1.15")!
        case .single: 1
        }
    }
    var maximumFactor: Decimal {
        switch self {
        case .standard: Decimal(string: "3.5")!
        case .reduced: Decimal(string: "2.5")!
        case .lab: Decimal(string: "1.3")!
        case .single: 1
        }
    }
}

/// Eine Ziffer aus dem amtlichen Gebührenverzeichnis. Erzeugt von `script/goae_katalog.py`.
struct GoaeEntry: Identifiable, Codable, Equatable, Sendable {
    var code: String
    var text: String
    /// Fehlt, wenn sich der Betrag aus einer anderen Leistung ergibt (z. B. Nummer 441).
    var points: Int?
    var section: String
    var sectionTitle: String
    var subsection: String?
    var rate: GoaeRate
    /// Amtliche Abrechnungsbestimmungen zu dieser Ziffer.
    var notes: [String]

    var id: String { code }

    /// Gebühr in Euro: Punktzahl × 5,82873 Cent × Faktor, kaufmännisch auf Cent gerundet (§ 5 Abs. 1 GOÄ).
    func fee(factor: Decimal) -> Decimal? {
        guard let points else { return nil }
        var value = Decimal(points) * Decimal(string: "0.0582873")! * factor, rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        return rounded
    }
}

/// Der GOÄ-Katalog mit Suche nach Ziffer und Stichwort. Klein- und Großschreibung und Umlaute zählen nicht.
struct GoaeCatalog: Sendable {
    private struct Indexed: Sendable {
        let entry: GoaeEntry
        let code: String
        let text: String
        let notes: String
    }
    private let items: [Indexed]

    init(entries: [GoaeEntry]) {
        items = entries.map {
            Indexed(entry: $0, code: Self.fold($0.code), text: Self.fold($0.text),
                    notes: Self.fold($0.notes.joined(separator: " ")))
        }
    }
    init(json: Data) throws {
        try self.init(entries: JSONDecoder().decode([GoaeEntry].self, from: json))
    }

    var count: Int { items.count }

    /// Treffer in dieser Reihenfolge: genaue Ziffer, Ziffer beginnt so, alle Wörter im Leistungstext, alle Wörter
    /// in den Bestimmungen. Innerhalb einer Stufe bleibt die amtliche Reihenfolge.
    func search(_ query: String) -> [GoaeEntry] {
        let words = Self.fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let whole = words.joined(separator: " ")
        var tiers: [[GoaeEntry]] = [[], [], [], []]
        for item in items {
            if item.code == whole { tiers[0].append(item.entry) }
            else if item.code.hasPrefix(whole) { tiers[1].append(item.entry) }
            else if words.allSatisfy(item.text.contains) { tiers[2].append(item.entry) }
            else if words.allSatisfy({ item.text.contains($0) || item.notes.contains($0) }) { tiers[3].append(item.entry) }
        }
        return tiers.flatMap { $0 }
    }

    /// Angleichung, damit „rontgen“ und „Röntgen“ dasselbe finden.
    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
    }
}
