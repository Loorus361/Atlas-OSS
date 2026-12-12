import Foundation

/// Deutsche Anzeige für den Bereich Gesundheit auf Mac und iPhone. Fehlende Beträge sind „—“, nie 0.
enum HealthText {
    private static let locale = Locale(identifier: "de_DE")

    static func payer(_ payer: HealthPayer) -> String {
        switch payer {
        case .beihilfe: "Beihilfe"
        case .insurer: "Barmenia"
        case .supplement: "Ergänzung"
        }
    }

    /// „1.234,56 €“.
    static func money(_ value: Decimal) -> String {
        value.formatted(.currency(code: "EUR").locale(locale).precision(.fractionLength(2)))
    }
    static func money(_ value: Decimal?) -> String { value.map { money($0) } ?? "—" }

    /// Eingabetext ohne Tausenderpunkt: „1234,56“.
    static func moneyInput(_ value: Decimal) -> String {
        value.formatted(.number.locale(locale).precision(.fractionLength(2)).grouping(.never))
    }
    static func factorInput(_ value: Decimal) -> String {
        value.formatted(.number.locale(locale).precision(.fractionLength(1...2)).grouping(.never))
    }

    /// „12,50“, „12.50“, „1.234,50“ oder „-3,20“; nil bei unlesbarem Text oder mehr als zwei Nachkommastellen.
    static func parseMoney(_ text: String) -> Decimal? {
        var t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "€", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        let negative = t.hasPrefix("-") || t.hasPrefix("−")
        if negative { t.removeFirst() }
        // Letztes Komma bzw. letzter Punkt mit höchstens zwei Ziffern dahinter ist das Dezimaltrennzeichen.
        if let sep = t.lastIndex(where: { $0 == "," || $0 == "." }), t.distance(from: sep, to: t.endIndex) - 1 <= 2 {
            let whole = t[..<sep].filter { $0 != "." && $0 != "," }
            t = whole + "." + t[t.index(after: sep)...]
        } else {
            t = t.filter { $0 != "." && $0 != "," }
        }
        guard t.range(of: #"^[0-9]+(\.[0-9]{1,2})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: t, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return negative ? -value : value
    }
    static func parseFactor(_ text: String) -> Decimal? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard t.range(of: #"^[0-9]{1,2}(\.[0-9]{1,2})?$"#, options: .regularExpression) != nil else { return nil }
        return Decimal(string: t, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// „02.07.2026“.
    static func day(_ key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 3 else { return key }
        return "\(parts[2]).\(parts[1]).\(parts[0])"
    }
    static func day(_ key: String?) -> String { key.map { day($0) } ?? "—" }

    /// Stand eines Kostenträgers für eine Position.
    static func claim(_ claim: HealthClaim, expected: Decimal) -> String {
        switch claim {
        case .notSubmitted: "nicht eingereicht"
        case .held: "zurückgehalten"
        case .notNeeded: "nicht nötig"
        case .due: "nachreichen · \(money(expected))"
        case .submitted(let day): "eingereicht \(Self.day(day))"
        case .settled(let value, _, _):
            value >= expected ? "erstattet \(money(value))"
                : value == 0 ? "abgelehnt" : "gekürzt · \(money(value)) von \(money(expected))"
        }
    }

    /// Stand eines Kostenträgers in Beträgen: „eingereicht 5,36 € · nachzureichen 2,36 €“.
    static func amounts(_ a: HealthAmounts) -> String {
        var parts: [String] = []
        if a.pending != 0 { parts.append("eingereicht \(money(a.pending))") }
        if a.due != 0 { parts.append("nachzureichen \(money(a.due))") }
        if a.notSubmitted != 0 { parts.append("nicht eingereicht \(money(a.notSubmitted))") }
        if a.held != 0 { parts.append("zurückgehalten \(money(a.held))") }
        if a.shortfall != 0 { parts.append("abgelehnt \(money(a.shortfall))") }
        return parts.isEmpty ? "Nichts offen" : parts.joined(separator: " · ")
    }

    static func phase(_ phase: HealthPhase) -> String {
        switch phase {
        case .open: "Zu erledigen"
        case .inProgress: "In Bearbeitung"
        case .held: "Zurückgehalten"
        case .done: "Abgeschlossen"
        }
    }

    static func task(_ task: HealthTask) -> String {
        switch task.kind {
        case .pay(let due): "Bezahlen bis \(day(due))"
        case .supplement(let amount): "Ergänzung nachreichen · \(money(amount))"
        case .deadline(let payer, let due): "\(payer == .beihilfe ? "Beihilfe-Frist" : "\(Self.payer(payer)): Verjährung") \(day(due))"
        case .awaitingDecision(let payer, let since): "\(Self.payer(payer)): Bescheid offen seit \(day(since))"
        case .bonusReview(let year): "Beitragsrückerstattung \(year) prüfen"
        }
    }

    static func bonus(_ verdict: HealthBonusVerdict) -> String {
        switch verdict.kind {
        case .nothingHeld: "Nichts zurückgehalten."
        case .onlyNeutralHeld: "Zurückgehalten sind nur Rechnungen, die der Rückerstattung nicht schaden. Sie können eingereicht werden."
        case .alreadyLost: "Für \(verdict.year) wurde schon eine Rechnung bei der Barmenia eingereicht; die Rückerstattung entfällt. Zurückgehaltene Rechnungen jetzt einreichen."
        case .amountMissing: "Mögliche Rückerstattung für \(verdict.year) eintragen, um zu vergleichen."
        case .submitPays: "Einreichen lohnt sich: zurückgehalten \(money(verdict.held)), Rückerstattung \(money(verdict.possible))."
        case .holdPays: "Zurückhalten lohnt sich: Rückerstattung \(money(verdict.possible)), zurückgehalten \(money(verdict.held))."
        }
    }
}

/// Bearbeitbare Position (Texte bis zum Sichern).
struct HealthPositionDraft: Identifiable, Equatable, Sendable {
    var id = UUID()
    var code = ""
    var text = ""
    var factor = ""
    var amount = ""
    var day: String?
    /// Zuletzt aus dem GOÄ-Katalog vorgeschlagener Betrag; eine eigene Eingabe weicht davon ab und bleibt stehen.
    var suggestedAmount: String?

    init() {}
    init(_ p: HealthPosition) {
        id = p.id; code = p.code ?? ""; text = p.text; factor = p.factor.map(HealthText.factorInput) ?? ""
        amount = HealthText.moneyInput(p.amount); day = p.day
    }
    var isValid: Bool {
        !text.trimmingCharacters(in: .whitespaces).isEmpty && HealthText.parseMoney(amount) != nil
            && (factor.isEmpty || HealthText.parseFactor(factor) != nil)
    }
    var position: HealthPosition? {
        guard isValid, let value = HealthText.parseMoney(amount) else { return nil }
        let cleanCode = code.trimmingCharacters(in: .whitespaces)
        return HealthPosition(id: id, code: cleanCode.isEmpty ? nil : cleanCode, text: text.trimmingCharacters(in: .whitespaces),
                              factor: factor.isEmpty ? nil : HealthText.parseFactor(factor), amount: value, day: day)
    }
}
