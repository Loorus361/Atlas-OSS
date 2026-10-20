import Foundation

/// Gesundheit: nachgebildet die vier Schreibfunktionen aus 011-gesundheit.sql. Abweichend vom häufigen Muster
/// (`CloudPush.versioned`) prüfen sie die Grundversion vor dem Löschvermerk (`conflict` vor `stale`), verlangen eine
/// Grundversion und lassen `format` bei Änderungen unverändert. Werte bleiben Text wie im lokalen Speicher.
enum HealthCloudRules {
    private static let common: [String: CloudColumnType] = [
        "p_id": .uuid, "p_deleted": .boolean, "p_edited_at": .timestamp, "p_format": .integer, "p_base_version": .integer,
    ]

    static let invoice = push("push_health_invoice", table: "health_invoices", name: "health_invoice", params: [
        "p_practice": .text, "p_invoice_day": .text, "p_treatment_day": .text, "p_number": .text, "p_due_day": .text,
        "p_paid_day": .text, "p_positions": .json, "p_beihilfe_percent": .integer, "p_insurer_held": .boolean,
        "p_bonus_neutral": .boolean, "p_note": .text,
    ], content: ["practice", "invoice_day", "treatment_day", "number", "due_day", "paid_day", "positions",
                 "beihilfe_percent", "insurer_held", "bonus_neutral", "note"]) { c in
        text(c.param("practice"), 200) && day(c.param("invoice_day"))
            && optional(c.param("treatment_day"), day) && optional(c.param("number")) { text($0, 100) }
            && optional(c.param("due_day"), day) && optional(c.param("paid_day"), day)
            && positions(c.param("positions"))
            && (c.param("beihilfe_percent").number.map { $0 >= 0 && $0 <= 100 } ?? false)
            && c.param("insurer_held").bool != nil && c.param("bonus_neutral").bool != nil
            && optional(c.param("note")) { text($0, 100_000) }
    }

    static let submission = push("push_health_submission", table: "health_submissions", name: "health_submission", params: [
        "p_payer": .text, "p_day": .text, "p_invoice_ids": .json, "p_note": .text,
    ], content: ["payer", "day", "invoice_ids", "note"]) { c in
        payer(c.param("payer")) && day(c.param("day")) && invoiceIDs(c.param("invoice_ids"))
            && optional(c.param("note")) { text($0, 100_000) }
    }

    static let decision = push("push_health_decision", table: "health_decisions", name: "health_decision", params: [
        "p_payer": .text, "p_day": .text, "p_reference": .text, "p_results": .json, "p_forwards_shortfall": .boolean,
        "p_note": .text,
    ], content: ["payer", "day", "reference", "results", "forwards_shortfall", "note"]) { c in
        payer(c.param("payer")) && day(c.param("day")) && optional(c.param("reference")) { text($0, 100) }
            && results(c.param("results")) && c.param("forwards_shortfall").bool != nil
            && optional(c.param("note")) { text($0, 100_000) }
    }

    static let bonusYear = push("push_health_bonus_year", table: "health_bonus_years", name: "health_bonus_year", params: [
        "p_year": .integer, "p_amount": .text,
    ], content: ["year", "amount"], valid: { c in
        (c.param("year").number.map { $0 >= 2000 && $0 <= 2200 } ?? false) && decimal(c.param("amount"), 0, 1_000_000, zero: true)
    }) { c in
        // Je Jahr höchstens eine aktive Zeile: Eine andere aktive desselben Jahres ergibt einen Konflikt mit dieser.
        guard !c.deleted else { return nil }
        let other = try c.lookup.rows("health_bonus_years").first {
            $0["year"] == c.param("year") && ($0["deleted_at"] ?? .null).isNull && $0["id"] != c.param("id")
        }
        return other.map { .respond(status: "conflict", record: $0) }
    }

    static let all = [invoice, submission, decision, bonusYear]

    // MARK: Muster

    private static func push(_ rpc: String, table: String, name: String, params: [String: CloudColumnType], content: [String],
                             valid: @escaping @Sendable (CloudPushContext) -> Bool,
                             before: (@Sendable (CloudPushContext) throws -> CloudPushOutcome?)? = nil) -> CloudPush {
        CloudPush(rpc: rpc, table: table, responseKey: "record", params: common.merging(params) { $1 }) { c in
            guard c.param("id").string != nil, c.param("deleted").bool != nil, CloudCoding.instant(c.param("edited_at")) != nil,
                  c.param("format").int == 1, let base = c.param("base_version").int, base >= 0, valid(c) else {
                throw CloudPushError.invalid("Invalid \(name) parameters")
            }
                if let early = try before?(c) { return early }
            if let existing = c.existing {
                let deleted = c.isDeleted(existing)
                if c.same(existing, content + ["format"]), deleted == c.deleted { return .respond(status: "ok", record: existing) }
                if c.version(existing) != c.baseVersion { return .respond(status: "conflict", record: existing) }
                if deleted { return .respond(status: "stale", record: existing) }
                if c.deleted {
                    // Nur Löschvermerk und Abgleichsdaten, keine Änderung am historischen Inhalt.
                    return .write(status: "ok", record: c.updated(existing, set: ["edited_at"], extra: ["deleted_at": .string(c.now)]))
                }
                return .write(status: "ok", record: c.updated(existing, set: content + ["edited_at"]))
            }
            if c.baseVersion != 0 { return .respond(status: "conflict", record: nil) }
            return .write(status: "ok", record: c.inserted(content + ["format", "edited_at"]))
        }
    }

    // MARK: Prüfungen wie atlas_private.health_*

    private static func optional(_ value: CloudJSON, _ check: (CloudJSON) -> Bool) -> Bool { value.isNull || check(value) }

    private static func payer(_ value: CloudJSON) -> Bool { ["beihilfe", "insurer", "supplement"].contains(value.string ?? "") }

    /// Rand-Leerraum wie `atlas_private.private_text` (009-privat.sql).
    private static let edgeSpace = CharacterSet(charactersIn: "\u{0009}\u{000A}\u{000B}\u{000C}\u{000D}\u{0020}\u{0085}\u{00A0}"
        + "\u{1680}\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}\u{200A}\u{200B}"
        + "\u{2028}\u{2029}\u{202F}\u{205F}\u{3000}")

    /// `health_text`: nicht leer, ohne Rand-Leerraum, höchstens `maximum` Bytes.
    static func text(_ value: CloudJSON, _ maximum: Int) -> Bool {
        guard let text = value.string, let first = text.unicodeScalars.first, let last = text.unicodeScalars.last else { return false }
        return !edgeSpace.contains(first) && !edgeSpace.contains(last) && text.utf8.count <= maximum
    }

    /// `health_day`: `JJJJ-MM-TT` und ein gültiges Datum.
    static func day(_ value: CloudJSON) -> Bool {
        guard let text = value.string, text.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil else { return false }
        let parts = text.split(separator: "-").compactMap { Int($0) }
        let (year, month, dayOfMonth) = (parts[0], parts[1], parts[2])
        guard year >= 1, (1...12).contains(month), dayOfMonth >= 1 else { return false }
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
        return dayOfMonth <= days
    }

    /// `health_decimal`: Text mit höchstens zwei Nachkommastellen innerhalb der Grenzen.
    static func decimal(_ value: CloudJSON, _ minimum: Decimal, _ maximum: Decimal, zero: Bool) -> Bool {
        guard let text = value.string, text.count <= 30,
              text.range(of: #"^-?[0-9]+(\.[0-9]{1,2})?$"#, options: .regularExpression) != nil,
              let number = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else { return false }
        return number >= minimum && number <= maximum && (zero || number != 0)
    }

    static func uuid(_ value: CloudJSON) -> Bool {
        value.string?.range(of: #"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"#,
                            options: .regularExpression) != nil
    }

    /// Objekt, das nur die erlaubten Schlüssel hat; `required` müssen Text sein, `nullable` fehlen, Text oder null.
    private static func fields(_ value: CloudJSON, required: [String], nullable: [String]) -> [String: CloudJSON]? {
        guard case .object(let item) = value, Set(item.keys).isSubset(of: Set(required + nullable)),
              required.allSatisfy({ item[$0]?.string != nil }),
              nullable.allSatisfy({ item[$0] == nil || item[$0] == .null || item[$0]?.string != nil }) else { return nil }
        return item
    }

    static func positions(_ value: CloudJSON) -> Bool {
        guard let items = value.array, (1...300).contains(items.count) else { return false }
        var seen = Set<String>()
        var total: Decimal = 0
        for entry in items {
            guard let item = fields(entry, required: ["id", "text", "amount"], nullable: ["code", "factor", "day"]),
                  let id = item["id"], uuid(id), seen.insert(id.string!.lowercased()).inserted,
                  text(item["text"]!, 500), decimal(item["amount"]!, -1_000_000, 1_000_000, zero: false),
                  optional(item["code"] ?? .null, { text($0, 30) }),
                  optional(item["factor"] ?? .null, { decimal($0, 0, 100, zero: false) }),
                  optional(item["day"] ?? .null, day) else { return false }
            total += Decimal(string: item["amount"]!.string!, locale: Locale(identifier: "en_US_POSIX"))!
        }
        return total > 0
    }

    static func invoiceIDs(_ value: CloudJSON) -> Bool {
        guard let items = value.array, (1...200).contains(items.count) else { return false }
        var seen = Set<String>()
        return items.allSatisfy { uuid($0) && seen.insert($0.string!.lowercased()).inserted }
    }

    static func results(_ value: CloudJSON) -> Bool {
        guard let items = value.array, (1...3000).contains(items.count) else { return false }
        var seen = Set<String>()
        for entry in items {
            guard let item = fields(entry, required: ["invoice_id", "position_id", "reimbursed"], nullable: ["reason"]),
                  uuid(item["invoice_id"]!), uuid(item["position_id"]!),
                  seen.insert(item["position_id"]!.string!.lowercased()).inserted,
                  decimal(item["reimbursed"]!, -1_000_000, 1_000_000, zero: true),
                  optional(item["reason"] ?? .null, { text($0, 500) }) else { return false }
        }
        return true
    }
}
