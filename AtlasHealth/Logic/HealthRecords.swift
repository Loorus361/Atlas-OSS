import Foundation

/// Kostenträger einer Erstattung (docs/GESUNDHEIT.md). Die Aufteilung zwischen Beihilfe und Versicherung steht je
/// Rechnung; die Ergänzung erstattet nur, was die Beihilfe nicht übernommen hat.
enum HealthPayer: String, Codable, CaseIterable, Sendable {
    case beihilfe, insurer, supplement
}

/// Eine Rechnungsposition. GOÄ-Ziffer und Faktor sind optional (Apotheke, Impfstoff). Beträge in Euro mit zwei
/// Nachkommastellen; negativ nur für Minderungen (z. B. § 6a GOÄ).
struct HealthPosition: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var code: String?
    var text: String
    var factor: Decimal?
    var amount: Decimal
    /// Behandlungstag der Position, falls abweichend vom Behandlungsdatum der Rechnung.
    var day: String?
}

struct HealthInvoice: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var practice: String
    /// Rechnungsdatum; ab ihm läuft die Antragsfrist der Beihilfe.
    var invoiceDay: String
    var treatmentDay: String?
    var number: String?
    var dueDay: String?
    /// Tag der eigenen Zahlung; fehlend = noch nicht bezahlt.
    var paidDay: String?
    var positions: [HealthPosition]
    /// Anteil der Beihilfe in Prozent zum Zeitpunkt der Erfassung (Versicherung erhält den Rest). Wird gespeichert,
    /// damit ein späterer anderer Bemessungssatz frühere Rechnungen nicht umdeutet.
    var beihilfePercent = 50
    /// Bewusst nicht bei der Versicherung eingereicht (Beitragsrückerstattung).
    var insurerHeld = false
    /// Vorsorge, Schutzimpfung, Zahnprophylaxe o. Ä.: schadet der Beitragsrückerstattung nicht.
    var bonusNeutral = false
    var note: String?

    var total: Decimal { positions.reduce(0) { $0 + $1.amount } }
    var insurerPercent: Int { 100 - beihilfePercent }
    /// Jahr der Leistung (Behandlung, sonst Rechnung) für die Beitragsrückerstattung.
    var serviceYear: Int { Int((treatmentDay ?? invoiceDay).prefix(4)) ?? 0 }
}

/// Eine Einreichung bei einem Kostenträger; kann mehrere Rechnungen umfassen. Eine spätere Einreichung derselben
/// Rechnung beim selben Kostenträger (z. B. nach Rückfrage) gilt als neuer Vorgang.
struct HealthSubmission: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var payer: HealthPayer
    var day: String
    var invoiceIDs: [UUID]
    var note: String?
}

/// Erstattung einer Position laut Bescheid.
struct HealthResult: Codable, Equatable, Sendable {
    var invoiceID: UUID
    var positionID: UUID
    var reimbursed: Decimal
    var reason: String?
}

/// Bescheid bzw. Leistungsabrechnung; kann mehrere Rechnungen abdecken.
struct HealthDecision: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var payer: HealthPayer
    var day: String
    var reference: String?
    var results: [HealthResult]
    /// Nur Beihilfe: Fehlbeträge an die Ergänzung weitergeben (Aufgabe „Ergänzung nachreichen“). Aus bei Rückfrage
    /// der Beihilfe, wenn stattdessen erneut bei der Beihilfe eingereicht wird.
    var forwardsShortfall = true
    var note: String?
}

/// Mögliche Beitragsrückerstattung eines Jahres in Euro (einmal im Jahr eingetragen).
struct HealthBonusYear: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var year: Int
    var amount: Decimal
}

enum HealthError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let message) = self { message } else { nil } }
}

enum HealthValidation {
    static let maxAmount: Decimal = 1_000_000

    static func money(_ value: Decimal, allowNegative: Bool = false, allowZero: Bool = false) throws {
        var copy = value, rounded = Decimal()
        NSDecimalRound(&rounded, &copy, 2, .plain)
        let magnitude = value < 0 ? -value : value
        guard !value.isNaN, rounded == value, magnitude <= maxAmount,
              allowNegative || value >= 0, allowZero || value != 0 else {
            throw HealthError.invalid("Betrag prüfen (Euro mit höchstens zwei Nachkommastellen).")
        }
    }
    static func text(_ value: String, max: Int = 500, label: String) throws {
        guard !value.isEmpty, value == value.trimmingCharacters(in: .whitespacesAndNewlines), value.utf8.count <= max else {
            throw HealthError.invalid("\(label) prüfen (nicht leer, höchstens \(max) Bytes).")
        }
    }
    static func optionalText(_ value: String?, max: Int = 500, label: String) throws {
        if let value { try text(value, max: max, label: label) }
    }
    static func note(_ value: String?) throws {
        guard (value?.utf8.count ?? 0) <= 100_000 else { throw HealthError.invalid("Notiz ist zu lang.") }
    }
    static func factor(_ value: Decimal?) throws {
        guard var value else { return }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        guard !value.isNaN, value > 0, value <= 100, rounded == value else {
            throw HealthError.invalid("Faktor prüfen (größer als 0, höchstens zwei Nachkommastellen).")
        }
    }

    static func invoice(_ invoice: HealthInvoice) throws {
        try text(invoice.practice, max: 200, label: "Praxis")
        _ = try HealthDay.date(invoice.invoiceDay)
        try invoice.treatmentDay.map { _ = try HealthDay.date($0) }
        try invoice.dueDay.map { _ = try HealthDay.date($0) }
        try invoice.paidDay.map { _ = try HealthDay.date($0) }
        try optionalText(invoice.number, max: 100, label: "Rechnungsnummer")
        try note(invoice.note)
        guard (1...300).contains(invoice.positions.count) else {
            throw HealthError.invalid("Eine Rechnung braucht mindestens eine und höchstens 300 Positionen.")
        }
        guard Set(invoice.positions.map(\.id)).count == invoice.positions.count else {
            throw HealthError.invalid("Doppelte Position.")
        }
        for position in invoice.positions {
            try optionalText(position.code, max: 30, label: "GOÄ-Ziffer")
            try text(position.text, label: "Leistung")
            try factor(position.factor)
            try money(position.amount, allowNegative: true)
            try position.day.map { _ = try HealthDay.date($0) }
        }
        guard invoice.total > 0 else { throw HealthError.invalid("Der Rechnungsbetrag muss größer als 0 sein.") }
        guard (0...100).contains(invoice.beihilfePercent) else { throw HealthError.invalid("Aufteilung prüfen.") }
    }

    static func submission(_ submission: HealthSubmission) throws {
        _ = try HealthDay.date(submission.day)
        try note(submission.note)
        guard (1...200).contains(submission.invoiceIDs.count), Set(submission.invoiceIDs).count == submission.invoiceIDs.count else {
            throw HealthError.invalid("Eine Einreichung braucht mindestens eine Rechnung (jede nur einmal).")
        }
    }

    static func decision(_ decision: HealthDecision) throws {
        _ = try HealthDay.date(decision.day)
        try optionalText(decision.reference, max: 100, label: "Zeichen")
        try note(decision.note)
        guard (1...3000).contains(decision.results.count) else {
            throw HealthError.invalid("Ein Bescheid braucht mindestens eine Position.")
        }
        var seen = Set<UUID>()
        for result in decision.results {
            guard seen.insert(result.positionID).inserted else { throw HealthError.invalid("Position doppelt im Bescheid.") }
            try money(result.reimbursed, allowNegative: true, allowZero: true)
            try optionalText(result.reason, label: "Begründung")
        }
    }

    static func bonusYear(_ value: HealthBonusYear) throws {
        guard (2000...2200).contains(value.year) else { throw HealthError.invalid("Jahr prüfen.") }
        try money(value.amount, allowZero: true)
    }
}

func healthOptionalText(_ text: String?) -> String? {
    guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
    return text
}
