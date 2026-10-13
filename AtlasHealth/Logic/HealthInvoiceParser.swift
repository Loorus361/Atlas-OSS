import Foundation

/// Vorschlag aus einem gescannten Beleg. Alles optional: Was nicht sicher erkannt wird, bleibt leer statt geraten.
struct HealthInvoiceDraft: Equatable, Sendable {
    var practice: String?
    var invoiceDay: String?
    var treatmentDay: String?
    var number: String?
    var dueDay: String?
    /// Rechnungsbetrag laut Beleg, zur Prüfung gegen die Summe der Positionen.
    var total: Decimal?
    var positions: [HealthPosition] = []
}

/// Liest Textzeilen einer Arztrechnung (OCR oder PDF-Text, eine Zeile je Tabellenzeile) und schlägt Felder vor.
/// Rein heuristisch; die Erfassung zeigt alles zur Korrektur (docs/GESUNDHEIT.md).
enum HealthInvoiceParser {
    private static let money = #"-?\d{1,3}(?:\.\d{3})*,\d{2}|-?\d+,\d{2}"#
    private static let date = #"(?<!\d)(\d{1,2})\.(\d{1,2})\.(\d{4}|\d{2})(?!\d)"#
    private static let totalWords = ["rechnungsbetrag", "endbetrag", "gesamtbetrag", "summe", "gesamt", "zu zahlen", "betrag"]
    private static let skipWords = ["zwischensumme", "übertrag", "mwst", "umsatzsteuer", "iban", "bic", "seite", "konto"]

    static func parse(lines raw: [String]) -> HealthInvoiceDraft {
        let lines = raw.map { $0.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var draft = HealthInvoiceDraft()
        draft.practice = practice(lines)
        draft.invoiceDay = labeledDay(lines, labels: ["rechnungsdatum", "datum der rechnung", "rechnung vom", "datum"])
        draft.number = labeledNumber(lines)
        draft.dueDay = labeledDay(lines, labels: ["zahlbar bis", "fällig am", "fällig bis", "zahlungsziel"])
        if draft.dueDay == nil, let invoiceDay = draft.invoiceDay, let days = paymentDays(lines) {
            draft.dueDay = try? HealthDay.adding(days: days, to: invoiceDay)
        }
        var treatmentDays: [String] = []
        for line in lines {
            let lower = line.lowercased()
            if skipWords.contains(where: lower.contains) { continue }
            let amounts = matches(money, in: line)
            guard let last = amounts.last, let amount = parseMoney(last.text) else { continue }
            if totalWords.contains(where: lower.contains) {
                if draft.total == nil || amount > draft.total! { draft.total = amount }
                continue
            }
            if let position = position(line, amountRange: last.range, amount: amount) {
                draft.positions.append(position)
                if let day = position.day { treatmentDays.append(day) }
            }
        }
        draft.treatmentDay = treatmentDays.min()
        // Einheitlicher Behandlungstag steht an der Rechnung, nicht an jeder Position.
        if Set(treatmentDays).count == 1, treatmentDays.count == draft.positions.count {
            draft.positions = draft.positions.map { var p = $0; p.day = nil; return p }
        }
        return draft
    }

    // MARK: Positionen

    /// „12.09.2026  1  Beratung  2,3  10,72“; Datum, Ziffer und Faktor optional. Ohne Leistungstext keine Position.
    private static func position(_ line: String, amountRange: Range<String.Index>, amount: Decimal) -> HealthPosition? {
        var head = String(line[..<amountRange.lowerBound]).trimmingCharacters(in: .whitespaces)
        var day: String?
        if let match = matches(#"^"# + date, in: head).first, let parsed = dayKey(match.text) {
            day = parsed
            head = String(head[match.range.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        var factor: Decimal?
        // Faktor direkt vor dem Betrag, z. B. „2,3“ oder „1,15“; Anzahl „1“ davor wird übergangen.
        if let match = matches(#"(\d),(\d{1,2})\s*(?:x|×)?\s*(?:\d+\s*)?$"#, in: head).last {
            let text = String(head[match.range]).trimmingCharacters(in: .whitespaces)
            let number = text.prefix { $0.isNumber || $0 == "," }
            if let value = Decimal(string: number.replacingOccurrences(of: ",", with: "."), locale: Locale(identifier: "en_US_POSIX")),
               value > 0, value <= 7 {
                factor = value
                head = String(head[..<match.range.lowerBound]).trimmingCharacters(in: .whitespaces)
            }
        }
        var code: String?
        if let match = matches(#"^(?:[A-Z]?\d{1,4}[a-z]?|[A-Z]\s?\d{1,4})(?=\s)"#, in: head).first {
            code = String(head[match.range]).replacingOccurrences(of: " ", with: "")
            head = String(head[match.range.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        let text = head.trimmingCharacters(in: CharacterSet(charactersIn: " .:;-–"))
        guard text.count >= 3, text.contains(where: \.isLetter), (try? HealthValidation.money(amount, allowNegative: true)) != nil
        else { return nil }
        return HealthPosition(code: code, text: String(text.prefix(500)), factor: factor, amount: amount, day: day)
    }

    // MARK: Kopf

    private static func practice(_ lines: [String]) -> String? {
        let head = lines.prefix(8)
        let candidate = head.first { line in
            let lower = line.lowercased()
            return ["dr.", "praxis", "zahnarzt", "apotheke", "klinik", "labor", "mvz", "optik"].contains(where: lower.contains)
        } ?? head.first { $0.contains(where: \.isLetter) && matches(date, in: $0).isEmpty }
        return candidate.map { String($0.prefix(200)).trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private static func labeledDay(_ lines: [String], labels: [String]) -> String? {
        for label in labels {
            for (index, line) in lines.enumerated() where line.lowercased().contains(label) {
                let tail = line.lowercased().components(separatedBy: label).dropFirst().joined()
                let candidates = [tail, index + 1 < lines.count ? lines[index + 1] : ""]
                for text in candidates {
                    if let match = matches(date, in: text).first, let day = dayKey(match.text) { return day }
                }
            }
        }
        return nil
    }

    private static func labeledNumber(_ lines: [String]) -> String? {
        let pattern = #"(?i)rechnungs?\s*-?\s*(?:nr\.?|nummer)\s*:?\s*([A-Za-z0-9][A-Za-z0-9/\-.]{1,40})"#
        for line in lines {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let range = Range(match.range(at: 1), in: line) else { continue }
            return String(line[range]).trimmingCharacters(in: CharacterSet(charactersIn: ".:"))
        }
        return nil
    }

    private static func paymentDays(_ lines: [String]) -> Int? {
        for line in lines {
            guard let regex = try? NSRegularExpression(pattern: #"(?i)innerhalb\s+(?:von\s+)?(\d{1,3})\s+tag"#),
                  let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let range = Range(match.range(at: 1), in: line), let days = Int(line[range]), (1...180).contains(days) else { continue }
            return days
        }
        return nil
    }

    // MARK: Hilfen

    static func parseMoney(_ text: String) -> Decimal? {
        let clean = text.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        return Decimal(string: clean, locale: Locale(identifier: "en_US_POSIX"))
    }

    static func dayKey(_ text: String) -> String? {
        let parts = text.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let year = parts[2] < 100 ? 2000 + parts[2] : parts[2]
        let key = String(format: "%04d-%02d-%02d", year, parts[1], parts[0])
        return (try? HealthDay.date(key)) != nil ? key : nil
    }

    private static func matches(_ pattern: String, in text: String) -> [(text: String, range: Range<String.Index>)] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range, in: text).map { (String(text[$0]), $0) }
        }
    }
}
