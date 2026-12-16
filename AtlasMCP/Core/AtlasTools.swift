import Foundation

// Lokaler, rein lesender MCP-Server für Atlas (Issues #88, #121). Öffnet die Datenbanken der Mac-App je Abfrage nur
// lesend und beantwortet feste, fachlich vorgegebene Abfragen. Einrichtung: docs/ENTWICKLUNG.md#mcp-server.

enum AtlasTools {
    static let all: [Tool] = [
        Tool(name: "atlas_ueberblick",
             title: "Überblick",
             description: "Welche freigegebenen Atlas-Datenbanken vorhanden und lesbar sind und wie aktuell sie sind. Die Daten stammen aus der Mac-App; Einträge vom iPhone erscheinen erst nach deren nächstem Abgleich.") { _, context in
            let stores = Speicher.allCases.filter { context.allowedDomains.contains($0) }.map { store -> JSON in
                let url = store.url(environment: context.environment)
                var item: JSON = [
                    "bereich": store.rawValue,
                    "name": store.displayName,
                    "vorhanden": FileManager.default.fileExists(atPath: url.path),
                    "letzte_aenderung": orNull(store.stand(environment: context.environment)),
                ]
                if context.includeFilePaths { item["pfad"] = url.path }
                return item
            }
            return ["speicher": stores] as JSON
        },
        Tool(name: "atlas_heute",
             title: "Heute",
             description: "Tagesüberblick über alle für diesen Client freigegebenen Atlas-Bereiche in einem Aufruf: Rosies Fütterung, offene Mahlzeiten, fällige Medikamente, heutige Gassirunden, fällige Pflege, fällige Privat-Routinen und offene Gesundheitsaufgaben.") { _, context in
            UeberblickAbfragen.heute(allowedDomains: context.allowedDomains, environment: context.environment)
        },
        Tool(name: "atlas_suche",
             title: "Suche",
             description: "Durchsucht freigegebene Atlas-Bereiche nach einem Stichwort (Gassi-Notizen, Futter, Medikamente, Pflege, Privat-Tracker/Notizen, Praxen/Rechnungen/Bescheide). Groß-/Kleinschreibung und Umlaute zählen nicht.",
             properties: [
                "suchbegriff": ["type": "string", "description": "Gesuchtes Wort oder Teilwort."],
                "bereich": ["type": "string", "enum": Speicher.allCases.map(\.rawValue),
                            "description": "Optional auf einen Bereich eingrenzen."],
                "limit": ["type": "integer", "minimum": 1, "maximum": 100,
                          "description": "Höchstzahl Treffer (Standard: 30)."],
             ].merging(Schema.zeitraum) { current, _ in current },
             required: ["suchbegriff"]) { args, context in
            guard let query = try args.string("suchbegriff") else {
                throw ToolError("„suchbegriff“ muss angegeben werden.")
            }
            let bereich = try args.string("bereich")
            let limit = try args.int("limit", in: 1...100) ?? 30
            let hasTimeframe = ["tage", "von", "bis"].contains { key in
                args.values[key] != nil && !(args.values[key] is NSNull)
            }
            let zeitraum = hasTimeframe ? try Zeitraum.from(args, standardTage: 365) : nil
            return try UeberblickAbfragen.suche(
                suchbegriff: query,
                bereichFilter: bereich,
                zeitraum: zeitraum,
                limit: limit,
                allowedDomains: context.allowedDomains,
                environment: context.environment
            )
        },
        Tool(name: "gassi_letzte_runde",
             title: "Letzte Gassirunde",
             description: "Rosies letzte (oder laufende) Gassirunde mit aktiver Dauer, Pausen (inkl. markierter Pausen), Strecke, Wetter, Beobachtungen, Verweilorten und letzter Fütterung davor.",
             domain: .gassi) { _, context in
            let feedings = context.allowedDomains.contains(.rosie) ? RosieAbfragen.feedingTimes(environment: context.environment) : nil
            return try GassiAbfragen.letzteRunde(feedings: feedings, environment: context.environment)
        },
        Tool(name: "gassi_runden",
             title: "Gassirunden",
             description: "Gassirunden in einem Zeitraum (Standard: letzte 7 Tage) mit Summen für Anzahl, aktive Dauer und Strecke sowie Wetter je Runde; oder mit „id“ Details einer einzelnen Runde inkl. Verweilorten. Bewertungen 1–7; null = nicht erfasst.",
             domain: .gassi,
             properties: Schema.zeitraum.merging([
                "id": ["type": "string", "description": "Optional: UUID einer einzelnen Runde für Detailansicht inkl. Verweilorten."],
                "mit_verweilorten": ["type": "boolean", "description": "Optional: Verweilorte je Runde mitliefern (Standard: false)."],
             ]) { current, _ in current }) { args, context in
            let feedings = context.allowedDomains.contains(.rosie) ? RosieAbfragen.feedingTimes(environment: context.environment) : nil
            if let id = try args.string("id") {
                let hasTimeframe = ["tage", "von", "bis"].contains { key in
                    args.values[key] != nil && !(args.values[key] is NSNull)
                }
                if hasTimeframe {
                    throw ToolError("Entweder „id“ oder einen Zeitraum („tage“/„von“/„bis“) angeben, nicht beides.")
                }
                return try GassiAbfragen.runde(id: id, feedings: feedings, environment: context.environment)
            }
            let includeDwells = try args.bool("mit_verweilorten") ?? false
            return try GassiAbfragen.runden(
                try Zeitraum.from(args, standardTage: 7),
                feedings: feedings,
                includeDwells: includeDwells,
                environment: context.environment
            )
        },
        Tool(name: "rosie_fuetterung",
             title: "Fütterung",
             description: "Rosies Fütterungen je Futtertag (Standard: letzte 7 Tage): aktueller Futterplan inkl. Futtersorten, Mahlzeiten mit Uhrzeit, Futter, Gramm, kcal, Wasser und offene Mahlzeiten.",
             domain: .rosie,
             properties: Schema.zeitraum) { args, context in
            try RosieAbfragen.fuetterung(
                try Zeitraum.from(args, standardTage: 7, today: RosieAbfragen.currentFeedingDay),
                environment: context.environment
            )
        },
        Tool(name: "rosie_medikamente",
             title: "Medikamente",
             description: "Rosies Medikamente: aktive Einnahmezeiten (mit Uhrzeit, Dosis, Tablettenstärke, Enddatum) sowie je Tag gegebene und nicht erfasste Gaben (Standard: letzte 7 Tage).",
             domain: .rosie,
             properties: Schema.zeitraum) { args, context in
            try RosieAbfragen.medikamente(try Zeitraum.from(args, standardTage: 7), environment: context.environment)
        },
        Tool(name: "rosie_pflege",
             title: "Pflege",
             description: "Rosies Pflegeaufgaben mit Rhythmus, Fälligkeit (Text und Tage) sowie Erledigungen im Zeitraum (Standard: letzte 30 Tage).",
             domain: .pflege,
             properties: Schema.zeitraum) { args, context in
            try PflegeAbfragen.pflege(try Zeitraum.from(args, standardTage: 30), environment: context.environment)
        },
        Tool(name: "rosie_gewicht",
             title: "Rosies Gewicht",
             description: "Rosies Gewicht: Messungen im Zeitraum (Standard: letzte 90 Tage) mit Veränderung, Abstand zum Zielgewicht, Zielverlauf und letzter Messung.",
             domain: .pflege,
             properties: Schema.zeitraum) { args, context in
            try PflegeAbfragen.gewicht(try Zeitraum.from(args, standardTage: 90), environment: context.environment)
        },
        Tool(name: "privat",
             title: "Privat",
             description: "Bereich Privat (eigene Daten): Einnahmen-Tracker, gerätelokale Routinen mit Fälligkeit und eigenes Gewicht im Zeitraum (Standard: letzte 30 Tage).",
             domain: .privat,
             properties: Schema.zeitraum.merging([
                "tracker": ["type": "string", "description": "Optional: nach Tracker-Name filtern (Teilwort)."],
             ]) { current, _ in current }) { args, context in
            let tracker = try args.string("tracker")
            return try PrivatAbfragen.privat(
                try Zeitraum.from(args, standardTage: 30),
                trackerFilter: tracker,
                environment: context.environment
            )
        },
        Tool(name: "gesundheit_ueberblick",
             title: "Gesundheit · Überblick",
             description: "Überblick über Arztrechnungen, offene Aufgaben (Zahlungsfristen, Ergänzung nachreichen, 3-Jahres-Fristen, offene Bescheide), Summen je Kostenträger (Beihilfe, Barmenia, Ergänzung) und Beitragsrückerstattung.",
             domain: .gesundheit,
             properties: [
                "jahr": ["type": "integer", "minimum": 2000, "maximum": 2200,
                         "description": "Optional: auf ein Leistungsjahr eingrenzen."],
             ]) { args, context in
            try GesundheitAbfragen.ueberblick(jahr: try args.int("jahr", in: 2000...2200), environment: context.environment)
        },
        Tool(name: "gesundheit_rechnungen",
             title: "Gesundheit · Rechnungen",
             description: "Arztrechnungen mit abgeleitetem Erstattungsstand je Kostenträger, Eigenanteil und Zahlungsstatus. Optional filterbar nach Zeitraum, Leistungsjahr, Status und Praxis sowie mit GOÄ-Einzelpositionen.",
             domain: .gesundheit,
             properties: Schema.zeitraum.merging([
                "jahr": ["type": "integer", "minimum": 2000, "maximum": 2200,
                         "description": "Optional: auf ein Leistungsjahr eingrenzen."],
                "status": ["type": "string", "enum": ["alle", "offen", "in_bearbeitung", "zurueckgehalten", "erledigt", "unbezahlt"],
                           "description": "Optional: nach Status filtern (Standard: alle)."],
                "praxis": ["type": "string", "description": "Optional: nach Praxisname filtern (Teilwort)."],
                "mit_positionen": ["type": "boolean", "description": "Optional: GOÄ-Positionen und Bescheid-Ergebnisse je Position mitliefern (Standard: false)."],
             ]) { current, _ in current }) { args, context in
            let hasTimeframe = ["tage", "von", "bis"].contains { key in
                args.values[key] != nil && !(args.values[key] is NSNull)
            }
            let zeitraum = hasTimeframe ? try Zeitraum.from(args, standardTage: 365) : nil
            return try GesundheitAbfragen.rechnungen(
                zeitraum: zeitraum,
                jahr: try args.int("jahr", in: 2000...2200),
                statusFilter: try args.string("status"),
                praxisFilter: try args.string("praxis"),
                mitPositionen: try args.bool("mit_positionen") ?? false,
                environment: context.environment
            )
        },
    ]

    static func title(for toolName: String) -> String {
        if toolName == MCPAccessEntry.badKeyTool { return "Anfrage ohne gültigen Schlüssel" }
        return all.first(where: { $0.name == toolName })?.title ?? toolName
    }

    static func server(control: MCPControl, environment: [String: String] = ProcessInfo.processInfo.environment) -> MCPServer {
        MCPServer(
            name: "atlas",
            version: "3.0",
            instructions: """
                Atlas verwaltet persönliche Einträge und Daten zum Hund. Alle Werkzeuge lesen nur. Zeiten in Europe/Berlin. \
                null bedeutet nicht erfasst oder unbekannt, nie 0 oder nein. „stand“ zeigt, wann die Mac-App die Datenbank \
                zuletzt geändert hat; neuere Einträge vom iPhone fehlen bis zum nächsten Abgleich der Mac-App. \
                Nutze für einen schnellen Tagesstatus zuerst „atlas_heute“.
                """,
            tools: all,
            control: control,
            environment: environment
        )
    }
}
