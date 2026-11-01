import Foundation

/// Die fünf lokalen Datenbanken der Mac-App. Pfade wie in den Apps: `ATLAS_<…>_STORE` setzt eine einzelne Datei
/// (z. B. eine Prüfkopie), `ATLAS_TEST_STORE` legt sie daneben (auch Atlas Beta), sonst Application Support. Hier wird
/// nie ein Ordner oder eine Datei angelegt.
enum Speicher: String, CaseIterable {
    case rosie, gassi, pflege, privat, notizen

    private var environmentKey: String {
        switch self {
        case .rosie: "ATLAS_ROSIE_STORE"
        case .gassi: "ATLAS_GASSI_STORE"
        case .pflege: "ATLAS_CARE_STORE"
        case .privat: "ATLAS_PRIVATE_STORE"
        case .notizen: "ATLAS_NOTES_STORE"
        }
    }

    private var defaultPath: String {
        switch self {
        case .rosie: "Rosie/rosie.sqlite"
        case .gassi: "Gassi/gassi.sqlite"
        case .pflege: "Pflege/pflege.sqlite"
        case .privat: "Privat/privat.sqlite"
        case .notizen: "Notes/notes.sqlite"
        }
    }

    private var testSuffix: String {
        switch self {
        case .rosie: ".rosie.sqlite"
        case .gassi: ".gassi.sqlite"
        case .pflege: ".pflege.sqlite"
        case .privat: ".privat.sqlite"
        case .notizen: ".notes.sqlite"
        }
    }

    var url: URL { url(environment: ProcessInfo.processInfo.environment) }

    func url(environment: [String: String]) -> URL {
        if let custom = environment[environmentKey], !custom.isEmpty {
            return URL(fileURLWithPath: custom)
        }
        if let test = environment["ATLAS_TEST_STORE"], !test.isEmpty {
            return URL(fileURLWithPath: test + testSuffix)
        }
        // Prüfinstanz ohne eigenen Speicher für diesen Bereich: nie auf die echte Datei zurückfallen. Diesen Pfad kann es
        // nicht geben, die Abfrage endet also mit „nicht gefunden“.
        if MCPControl.isTestEnvironment(environment) {
            return URL(fileURLWithPath: "/dev/null/atlas-\(rawValue).sqlite")
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/\(defaultPath)")
    }

    /// Vorhandene Datei, sonst ein verständlicher Fehler (statt eine leere Datenbank anzulegen).
    func existingURL() throws -> URL {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ToolError("Datenbank \(rawValue) nicht gefunden: \(url.path)")
        }
        return url
    }

    /// Letzte Änderung der Datei: so aktuell sind die Daten (letzter Abgleich bzw. Eintrag der Mac-App).
    var stand: String? {
        guard let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        else { return nil }
        return Berlin.time(date)
    }
}
