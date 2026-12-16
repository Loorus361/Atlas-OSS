import Foundation

typealias JSON = [String: Any]

/// Laufzeitkontext eines Werkzeugaufrufs (Berechtigungen des aufrufenden Clients und Speicher-Umgebung).
struct MCPCallContext: Sendable {
    let allowedDomains: Set<Speicher>
    let includeFilePaths: Bool
    let environment: [String: String]

    init(allowedDomains: Set<Speicher>, includeFilePaths: Bool,
         environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.allowedDomains = allowedDomains
        self.includeFilePaths = includeFilePaths
        self.environment = environment
    }
}

/// Ein festes, fachlich vorgegebenes, rein lesendes Werkzeug; kein freies SQL.
struct Tool: @unchecked Sendable {
    let name: String
    let title: String
    let description: String
    /// Fachbereich des Werkzeugs; `nil` bei bereichsübergreifenden Werkzeugen (diese filtern selbst über `context.allowedDomains`).
    var domain: Speicher? = nil
    var properties: JSON = [:]
    var required: [String] = []
    let run: @Sendable (Args, MCPCallContext) throws -> Any

    init(name: String, title: String? = nil, description: String, domain: Speicher? = nil,
         properties: JSON = [:], required: [String] = [],
         run: @escaping @Sendable (Args, MCPCallContext) throws -> Any) {
        self.name = name
        self.title = title ?? name
        self.description = description
        self.domain = domain
        self.properties = properties
        self.required = required
        self.run = run
    }

    init(name: String, title: String? = nil, description: String, domain: Speicher? = nil,
         properties: JSON = [:], required: [String] = [],
         run: @escaping @Sendable (Args) throws -> Any) {
        self.init(name: name, title: title, description: description, domain: domain,
                  properties: properties, required: required) { args, _ in try run(args) }
    }

    var listing: JSON {
        var schema: JSON = ["type": "object", "properties": properties, "additionalProperties": false]
        if !required.isEmpty { schema["required"] = required }
        return [
            "name": name,
            "title": title,
            "description": description,
            "inputSchema": schema,
            "annotations": [
                "title": title,
                "readOnlyHint": true,
                "destructiveHint": false,
                "idempotentHint": true,
                "openWorldHint": false,
            ] as JSON,
        ]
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

    func bool(_ key: String) throws -> Bool? {
        guard let value = values[key], !(value is NSNull) else { return nil }
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
            throw ToolError("„\(key)“ muss ein Wahrheitswert (true/false) sein.")
        }
        return number.boolValue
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
