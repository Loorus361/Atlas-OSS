import Foundation

// Lokaler, rein lesender MCP-Server für Atlas (Issue #88). Öffnet die Datenbanken der Mac-App je Abfrage nur lesend
// und beantwortet feste, fachlich vorgegebene Abfragen. Einrichtung: docs/ENTWICKLUNG.md#mcp-server-fuer-claude.

enum AtlasTools {
    static let all: [Tool] = [
        Tool(name: "atlas_ueberblick",
             description: "Welche Atlas-Datenbanken vorhanden und lesbar sind und wie aktuell sie sind. Die Daten stammen aus der Mac-App; Einträge vom iPhone erscheinen erst nach deren nächstem Abgleich.") { _ in
            Speicher.allCases.map { store -> JSON in
                ["bereich": store.rawValue, "pfad": store.url.path,
                 "vorhanden": FileManager.default.fileExists(atPath: store.url.path),
                 "letzte_aenderung": orNull(store.stand)]
            }
        },
        Tool(name: "gassi_letzte_runde",
             description: "Rosies letzte (oder laufende) Gassirunde mit Dauer, Strecke, Beobachtungen, Verweilorten und letzter Fütterung davor.") { _ in
            try GassiAbfragen.letzteRunde(feedings: RosieAbfragen.feedingTimes())
        },
        Tool(name: "gassi_runden",
             description: "Gassirunden in einem Zeitraum (Standard: letzte 7 Tage) mit Summen für Anzahl, aktive Dauer und Strecke. Bewertungen 1–7; null = nicht erfasst.",
             properties: Schema.zeitraum) { args in
            try GassiAbfragen.runden(try Zeitraum.from(args, standardTage: 7), feedings: RosieAbfragen.feedingTimes())
        },
        Tool(name: "rosie_fuetterung",
             description: "Rosies Fütterungen je Futtertag (Standard: letzte 7 Tage): Mahlzeiten mit Uhrzeit, Futter, Gramm, kcal, Tagesplan und offene Mahlzeiten.",
             properties: Schema.zeitraum) { args in
            try RosieAbfragen.fuetterung(try Zeitraum.from(args, standardTage: 7, today: RosieAbfragen.currentFeedingDay))
        },
        Tool(name: "rosie_medikamente",
             description: "Rosies Medikamente: aktive Einnahmezeiten und je Tag gegebene sowie nicht erfasste Gaben (Standard: letzte 7 Tage).",
             properties: Schema.zeitraum) { args in
            try RosieAbfragen.medikamente(try Zeitraum.from(args, standardTage: 7))
        },
        Tool(name: "rosie_pflege",
             description: "Rosies Pflegeaufgaben mit Rhythmus und Fälligkeit sowie Erledigungen im Zeitraum (Standard: letzte 30 Tage).",
             properties: Schema.zeitraum) { args in
            try PflegeAbfragen.pflege(try Zeitraum.from(args, standardTage: 30))
        },
        Tool(name: "rosie_gewicht",
             description: "Rosies Gewicht: Messungen im Zeitraum (Standard: letzte 90 Tage) mit Veränderung, Abstand zum Zielgewicht und letzter Messung.",
             properties: Schema.zeitraum) { args in
            try PflegeAbfragen.gewicht(try Zeitraum.from(args, standardTage: 90))
        },
        Tool(name: "privat",
             description: "Bereich Privat (eigene Daten): Einnahmen-Tracker (z. B. Flohsamenschalen) und eigenes Gewicht im Zeitraum (Standard: letzte 30 Tage).",
             properties: Schema.zeitraum) { args in
            try PrivatAbfragen.privat(try Zeitraum.from(args, standardTage: 30))
        },
        Tool(name: "notizen",
             description: "Atlas-Notizen, neueste zuerst. Suche wie in der App: Text oder #Tag. Optional nach Bereich filtern.",
             properties: [
                "suche": ["type": "string", "description": "Suchtext oder #Tag; leer = alle."],
                "bereich": ["type": "string", "enum": ["rosie", "arbeit", "privat", "ohne"],
                            "description": "Nur Notizen dieses Bereichs; „ohne“ = ohne Bereich."],
                "limit": ["type": "integer", "minimum": 1, "maximum": 200, "description": "Höchstzahl (Standard 20)."],
             ]) { args in
            try NotizenAbfragen.notizen(suche: try args.string("suche"), bereich: try args.string("bereich"),
                                        limit: try args.int("limit", in: 1...200) ?? 20)
        },
    ]

    static func server(control: MCPControl) -> MCPServer {
        MCPServer(
            name: "atlas",
            version: "2.0",
            instructions: """
                Atlas verwaltet persönliche Einträge und Daten zum Hund. Alle Werkzeuge lesen nur. Zeiten in Europe/Berlin. \
                null bedeutet nicht erfasst oder unbekannt, nie 0 oder nein. „stand“ zeigt, wann die Mac-App die Datenbank \
                zuletzt geändert hat; neuere Einträge vom iPhone fehlen bis zum nächsten Abgleich der Mac-App.
                """,
            tools: all,
            control: control
        )
    }
}
