import Foundation

typealias JSON = [String: Any]

/// Ein festes, fachlich vorgegebenes Werkzeug; kein freies SQL.
struct Tool: @unchecked Sendable {
    let name: String
    let description: String
    var properties: JSON = [:]
    let run: @Sendable (Args) throws -> Any

    var listing: JSON {
        ["name": name, "description": description,
         "inputSchema": ["type": "object", "properties": properties, "additionalProperties": false]]
    }
}

struct ToolError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Aufrufparameter mit Typprüfung; Fehler nennen den Parameter.
struct Args {
    let values: JSON
    init(_ values: JSON) { self.values = values }

    func string(_ key: String) throws -> String? {
        guard let value = values[key], !(value is NSNull) else { return nil }
        guard let text = value as? String else { throw ToolError("„\(key)“ muss Text sein.") }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func int(_ key: String, in range: ClosedRange<Int>) throws -> Int? {
        guard let value = values[key], !(value is NSNull) else { return nil }
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let int = Int(exactly: number.doubleValue), range.contains(int) else {
            throw ToolError("„\(key)“ muss eine ganze Zahl von \(range.lowerBound) bis \(range.upperBound) sein.")
        }
        return int
    }
}

/// Fehlende Werte erscheinen als `null` (= nicht erfasst bzw. unbekannt), nie als 0 oder „nein“.
func orNull(_ value: Any?) -> Any { value ?? NSNull() }

/// Gemeinsame Parameterbeschreibungen.
enum Schema {
    static var zeitraum: JSON { [
        "tage": ["type": "integer", "minimum": 1, "maximum": 3660,
                 "description": "Die letzten n Kalendertage einschließlich heute (Europe/Berlin), z. B. 7 = letzte Woche, 30 = letzter Monat."],
        "von": ["type": "string", "description": "Erster Tag (YYYY-MM-DD), einschließlich. Statt „tage“."],
        "bis": ["type": "string", "description": "Letzter Tag (YYYY-MM-DD), einschließlich. Ohne Angabe: heute."],
    ] }
}
