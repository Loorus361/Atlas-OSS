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

    /// Vorschlag für das Feld „Leistung“ einer Rechnungsposition; längere amtliche Texte werden gekürzt, weil eine
    /// Position höchstens 500 Bytes fasst (`HealthValidation`).
    var positionText: String {
        guard text.utf8.count > 500 else { return text }
        var cut = ""
        for word in text.split(separator: " ") {
            let next = cut.isEmpty ? String(word) : "\(cut) \(word)"
            guard next.utf8.count <= 496 else { break }
            cut = next
        }
        return cut + " …"
    }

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
    /// Der mitgelieferte Katalog (Mac und iPhone); wird beim ersten Zugriff gelesen.
    static let bundled = Result {
        guard let url = Bundle.main.url(forResource: "goae-katalog", withExtension: "json") else {
            throw HealthError.invalid("Der GOÄ-Katalog fehlt in der App.")
        }
        return try GoaeCatalog(json: Data(contentsOf: url))
    }

    private let items: [Indexed]
    private let byCode: [String: GoaeEntry]

    init(entries: [GoaeEntry]) {
        items = entries.map {
            Indexed(entry: $0, code: Self.fold($0.code), text: Self.fold($0.text),
                    notes: Self.fold($0.notes.joined(separator: " ")))
        }
        byCode = Dictionary(items.map { ($0.code, $0.entry) }, uniquingKeysWith: { first, _ in first })
    }
    init(json: Data) throws {
        try self.init(entries: JSONDecoder().decode([GoaeEntry].self, from: json))
    }

    var count: Int { items.count }

    func entry(code: String) -> GoaeEntry? {
        byCode[Self.fold(code.trimmingCharacters(in: .whitespaces))]
    }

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

extension HealthPositionDraft {
    /// Einzelgebühr als Vergleich. Der Beleg kann mehrere Einheiten oder Sonderfälle enthalten.
    func scanWarning(catalog: GoaeCatalog?) -> String? {
        guard let entry = catalog?.entry(code: code), entry.points != nil,
              let value = HealthText.parseMoney(amount), value > 0 else { return nil }
        guard let multiplier = HealthText.parseFactor(factor) else {
            return "GOÄ \(entry.code) · Bitte den Faktor auf dem Beleg prüfen."
        }
        guard let fee = entry.fee(factor: multiplier), fee != value else { return nil }
        return "GOÄ \(entry.code) · Bei Faktor \(HealthText.factorInput(multiplier)) kostet eine Leistung \(HealthText.money(fee)). Bitte Ziffer, Anzahl und Betrag prüfen."
    }

    /// Höchster Wert der Pfeile und des Rads am Faktorfeld; von Hand ist mehr möglich (`HealthText.parseFactor`).
    static let factorStepLimit: Decimal = 10

    /// Der Nutzer ändert die Ziffer: Leistung, üblicher Faktor und Betrag kommen aus dem Katalog. Eigene Eingaben bleiben,
    /// nur leere oder noch vorgeschlagene Felder folgen der Ziffer.
    mutating func setCode(_ new: String, catalog: GoaeCatalog?) {
        let before = catalog?.entry(code: code)
        let after = catalog?.entry(code: new)
        code = new
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed == before?.positionText { text = after?.positionText ?? "" }
        if factor.isEmpty || factor == before.map({ HealthText.factorInput($0.rate.regularFactor) }) {
            factor = after.map { HealthText.factorInput($0.rate.regularFactor) } ?? ""
        }
        refreshAmount(catalog: catalog)
    }

    /// Der Nutzer ändert den Faktor; ein noch vorgeschlagener Betrag rechnet mit. Halbfertige Eingaben („2,“) ändern nichts.
    mutating func setFactor(_ new: String, catalog: GoaeCatalog?) {
        factor = new
        if HealthText.parseFactor(new) != nil { refreshAmount(catalog: catalog) }
    }

    /// Faktor um 0,1 ändern, zwischen 1,0 und `factorStepLimit`. Ein leeres Feld beginnt bei 1,0.
    mutating func stepFactor(up: Bool, catalog: GoaeCatalog?) {
        let step = Decimal(string: "0.1")!
        let next = HealthText.parseFactor(factor).map { min(Self.factorStepLimit, max(1, up ? $0 + step : $0 - step)) } ?? 1
        setFactor(HealthText.factorInput(next), catalog: catalog)
    }

    /// Werte des Faktor-Rads in 0,05-Schritten; ein abweichender aktueller Wert wird einsortiert.
    static func factorChoices(including current: String) -> [String] {
        var values = (20...Int(truncating: factorStepLimit * 20 as NSDecimalNumber)).map { Decimal($0) / 20 }
        if let value = HealthText.parseFactor(current), !values.contains(value) {
            values.append(value)
            values.sort()
        }
        return values.map(HealthText.factorInput)
    }

    /// Betrag aus Punkten und Faktor, solange er leer ist oder noch dem letzten Vorschlag entspricht.
    private mutating func refreshAmount(catalog: GoaeCatalog?) {
        guard amount.isEmpty || amount == suggestedAmount else { return }
        let fee = catalog?.entry(code: code).flatMap { entry in HealthText.parseFactor(factor).flatMap(entry.fee(factor:)) }
        suggestedAmount = fee.map(HealthText.moneyInput)
        amount = suggestedAmount ?? ""
    }
}
