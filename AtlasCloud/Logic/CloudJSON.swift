import Foundation

/// Eine Zeile in der Form, die der frühere Server lieferte (Postgres `to_jsonb`): Spaltenname → Wert.
typealias CloudRow = [String: CloudJSON]

/// JSON-Wert einer nachgebildeten Serverzeile. Zahlen bleiben `Decimal`, damit Mengen und Energiegehalte exakt bleiben.
enum CloudJSON: Sendable, Equatable, Codable {
    case null
    case bool(Bool)
    case number(Decimal)
    case string(String)
    case array([CloudJSON])
    case object([String: CloudJSON])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let value = try? c.decode(Bool.self) { self = .bool(value) }
        else if let value = try? c.decode(Decimal.self) { self = .number(value) }
        else if let value = try? c.decode(String.self) { self = .string(value) }
        else if let value = try? c.decode([CloudJSON].self) { self = .array(value) }
        else { self = .object(try c.decode([String: CloudJSON].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let value): try c.encode(value)
        case .number(let value): try c.encode(value)
        case .string(let value): try c.encode(value)
        case .array(let value): try c.encode(value)
        case .object(let value): try c.encode(value)
        }
    }

    var isNull: Bool { self == .null }
    var string: String? { if case .string(let value) = self { value } else { nil } }
    var bool: Bool? { if case .bool(let value) = self { value } else { nil } }
    var number: Decimal? { if case .number(let value) = self { value } else { nil } }
    var int: Int? { number.map { NSDecimalNumber(decimal: $0).intValue } }
    var array: [CloudJSON]? { if case .array(let value) = self { value } else { nil } }
}

/// Spaltentypen der Serverfunktionen; bestimmen, wie Parameter in die Zeilenform gebracht und verglichen werden.
enum CloudColumnType: Sendable {
    case text, uuid, boolean, integer, numeric, timestamp, date, json, textArray, intArray
}

enum CloudCodingError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let message) = self { message } else { nil } }
}

enum CloudCoding {
    /// Bringt einen Parameterwert in die Form, die Postgres in `to_jsonb` ausgibt. Zeitpunkte werden dabei
    /// mikrosekundengenau in UTC umgeschrieben, Dezimalzahlen als Zahl statt Text abgelegt.
    static func normalize(_ value: CloudJSON, as type: CloudColumnType) throws -> CloudJSON {
        if value.isNull { return .null }
        switch type {
        case .numeric:
            switch value {
            case .number: return value
            case .string(let text):
                guard let number = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
                      text.range(of: #"^-?[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil
                else { throw CloudCodingError.invalid("Ungültige Dezimalzahl: \(text)") }
                return .number(number)
            default: throw CloudCodingError.invalid("Dezimalzahl erwartet")
            }
        case .integer:
            if case .string(let text) = value, let number = Int64(text) { return .number(Decimal(number)) }
            return value
        case .uuid:
            if case .string(let text) = value { return .string(text.lowercased()) }
            return value
        case .timestamp:
            guard case .string(let text) = value else { throw CloudCodingError.invalid("Zeitpunkt erwartet") }
            return .string(try timestamp(text))
        case .json:
            // Manche Parameter senden jsonb als Text; gespeichert wird wie auf dem Server die Struktur.
            if case .string(let text) = value, let data = text.data(using: .utf8),
               let parsed = try? JSONDecoder().decode(CloudJSON.self, from: data), parsed.array != nil || parsed.isObject {
                return parsed
            }
            return value
        case .text, .boolean, .date, .textArray, .intArray:
            return value
        }
    }

    /// Zeitpunkt wie Postgres: `2026-10-20T19:18:50.123456+00:00`, Nachkommastellen ohne Nullen am Ende.
    static func timestamp(_ text: String) throws -> String {
        let pattern = #"^(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2}:\d{2})(?:\.(\d{1,9}))?(Z|[+-]\d{2}(?::?\d{2})?)$"#
        guard let match = text.firstMatch(of: try Regex(pattern)),
              let day = match.output[1].substring, let time = match.output[2].substring,
              let zone = match.output[4].substring else {
            throw CloudCodingError.invalid("Ungültiger Zeitpunkt: \(text)")
        }
        let fraction = match.output[3].substring.map(String.init) ?? ""
        var offset = zone == "Z" ? "+00:00" : String(zone)
        if offset.count == 3 { offset += ":00" } else if !offset.contains(":") {
            offset.insert(":", at: offset.index(offset.startIndex, offsetBy: 3))
        }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime]
        guard let whole = parser.date(from: "\(day)T\(time)\(offset)") else {
            throw CloudCodingError.invalid("Ungültiger Zeitpunkt: \(text)")
        }
        var micro = String(fraction.prefix(6))
        if fraction.count > 6, let next = fraction.dropFirst(6).first, next >= "5" {
            // Postgres rundet auf Mikrosekunden; der seltene Übertrag auf die nächste Sekunde ist eingeschlossen.
            let rounded = (Int(micro.padding(toLength: 6, withPad: "0", startingAt: 0)) ?? 0) + 1
            if rounded == 1_000_000 { return format(whole.addingTimeInterval(1), micro: "") }
            micro = String(format: "%06d", rounded)
        }
        return format(whole, micro: micro)
    }

    /// Vergleichbarer Zeitpunkt (Sekunden seit 1970 als Dezimalzahl, mikrosekundengenau); `nil` bei fehlendem Wert.
    static func instant(_ value: CloudJSON) -> Decimal? {
        guard let text = value.string, let canonical = try? timestamp(text) else { return nil }
        let parts = canonical.dropLast(6).split(separator: ".", maxSplits: 1)
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime]
        guard let whole = parser.date(from: parts[0] + "Z") else { return nil }
        let fraction = parts.count > 1 ? Decimal(string: "0." + parts[1]) ?? 0 : 0
        return Decimal(Int64(whole.timeIntervalSince1970)) + fraction
    }

    static func timestamp(_ date: Date) -> String {
        let seconds = date.timeIntervalSince1970
        var whole = seconds.rounded(.down)
        var micro = Int(((seconds - whole) * 1_000_000).rounded())
        if micro == 1_000_000 { whole += 1; micro = 0 }
        return format(Date(timeIntervalSince1970: whole), micro: String(format: "%06d", micro))
    }

    private static func format(_ whole: Date, micro: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withFullTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        formatter.timeZone = TimeZone(identifier: "UTC")
        let base = String(formatter.string(from: whole).dropLast())  // ohne „Z“
        var digits = micro.padding(toLength: 6, withPad: "0", startingAt: 0)
        while digits.hasSuffix("0") { digits.removeLast() }
        return base + (digits.isEmpty ? "" : "." + digits) + "+00:00"
    }

    /// Kodierer wie beim früheren Serverzugang: Zeitpunkte als ISO-8601-Text.
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(timestamp(date))
        }
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    static func row(from data: Data) throws -> CloudRow {
        guard case .object(let row) = try JSONDecoder().decode(CloudJSON.self, from: data) else {
            throw CloudCodingError.invalid("Zeile ist kein JSON-Objekt")
        }
        return row
    }

    static func data(_ value: some Encodable) throws -> Data { try encoder.encode(value) }
}

extension CloudJSON {
    var isObject: Bool { if case .object = self { true } else { false } }
}
