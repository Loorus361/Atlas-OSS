import Foundation
import Testing
@testable import AtlasCareLogic
@testable import AtlasGassiLogic
@testable import AtlasHealthLogic
@testable import AtlasLogic
@testable import AtlasMCPLogic
@testable import AtlasPrivateLogic
import AtlasRhythmLogic

/// Prüft neue und erweiterte Fachwerkzeuge gegen isolierte temporäre Datenbanken über explizite `environment`-Übergabe
/// (ohne prozessweites `setenv` und ohne echte Daten zu berühren).
@Suite struct MCPDomainToolsTests {
    private func withTempStores(_ body: ([String: String], MCPControl) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "atlas-mcp-domains-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let env = ["ATLAS_TEST_STORE": dir.appending(path: "atlas").path]
        let control = MCPControl(directory: dir.appending(path: "mcp"), isTestInstance: true)
        try body(env, control)
    }

    @Test func gesundheitUeberblickUndRechnungenUndBereichsschutz() throws {
        try withTempStores { env, control in
            let healthStore = HealthStore(try HealthDatabase.open(at: Speicher.gesundheit.url(environment: env)))
            let invoice = HealthInvoice(
                practice: "Dr. Beispiel Berlin",
                invoiceDay: "2026-10-10",
                treatmentDay: "2026-10-08",
                number: "R-2026-42",
                dueDay: "2026-11-10",
                positions: [
                    HealthPosition(code: "1", text: "Beratung", factor: Decimal(string: "2.3"), amount: Decimal(string: "10.72")!),
                    HealthPosition(code: "5", text: "Untersuchung", factor: Decimal(string: "2.3"), amount: Decimal(string: "10.72")!),
                ]
            )
            try healthStore.saveInvoice(invoice)
            try healthStore.setBonus(year: 2026, amount: Decimal(string: "600.00")!)

            let (fullClient, _) = try control.createClient(name: "Voll", allowedDomains: MCPClientRecord.allDomains)
            let (noHealthClient, _) = try control.createClient(name: "Ohne Gesundheit", allowedDomains: MCPClientRecord.defaultDomains)
            let server = AtlasTools.server(control: control, environment: env)

            // Mit Freigabe: Gesundheit-Werkzeuge liefern abgeleitete Daten.
            let overviewReply = server.handle(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"gesundheit_ueberblick","arguments":{}}}"#, client: fullClient)
            let overviewStructured = (overviewReply?["result"] as? [String: Any])?["structuredContent"] as? [String: Any]
            #expect(overviewStructured?["rechnungen_anzahl"] as? Int == 1)
            #expect(overviewStructured?["unbezahlt_anzahl"] as? Int == 1)

            let invReply = server.handle(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"gesundheit_rechnungen","arguments":{"mit_positionen":true,"praxis":"beispiel"}}}"#, client: fullClient)
            let invStructured = (invReply?["result"] as? [String: Any])?["structuredContent"] as? [String: Any]
            #expect(invStructured?["anzahl"] as? Int == 1)
            let items = invStructured?["rechnungen"] as? [[String: Any]] ?? []
            #expect((items.first?["positionen"] as? [[String: Any]])?.count == 2)

            // Ohne Freigabe: Gesundheit wird weder in atlas_heute noch in atlas_suche geleakt.
            let todayReply = server.handle(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"atlas_heute","arguments":{}}}"#, client: noHealthClient)
            let todayStructured = (todayReply?["result"] as? [String: Any])?["structuredContent"] as? [String: Any]
            #expect(todayStructured?["gesundheit"] == nil)

            let searchReply = server.handle(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"atlas_suche","arguments":{"suchbegriff":"Beispiel"}}}"#, client: noHealthClient)
            let searchStructured = (searchReply?["result"] as? [String: Any])?["structuredContent"] as? [String: Any]
            #expect(searchStructured?["treffer_gesamt"] as? Int == 0)

            let searchFullReply = server.handle(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"atlas_suche","arguments":{"suchbegriff":"Beispiel"}}}"#, client: fullClient)
            let searchFullStructured = (searchFullReply?["result"] as? [String: Any])?["structuredContent"] as? [String: Any]
            #expect(searchFullStructured?["treffer_gesamt"] as? Int == 1)
        }
    }

    @Test func gassiMarkiertePausenUndWetterWerdenAusgegeben() throws {
        try withTempStores { env, control in
            let gassiStore = GassiStore(try GassiDatabase.open(at: Speicher.gassi.url(environment: env)))
            let start = Date.now.addingTimeInterval(-3600)
            let walk = try gassiStore.startWalk(at: start)
            let weather = WeatherSnapshot(
                fetchedAt: start,
                source: "open-meteo",
                locationSource: .home,
                location: WeatherCoordinate(latitude: 52.52, longitude: 13.40),
                temperatureCelsius: 14.5,
                weatherCode: 2,
                precipitationMm: 0,
                windSpeedKmh: 12
            )
            try gassiStore.updateWalk(walk.id, now: start.addingTimeInterval(1500)) { w in
                try w.startRest(at: start.addingTimeInterval(600))
                try w.endRest(at: start.addingTimeInterval(1200))
                try w.attachWeather(weather)
                w.notes = "Schöne Runde am Kanal"
            }
            try gassiStore.finish(walk.id, at: start.addingTimeInterval(2400))

            let (client, _) = try control.createClient(name: "Test", allowedDomains: MCPClientRecord.defaultDomains)
            let server = AtlasTools.server(control: control, environment: env)

            let gassiReply = server.handle(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"gassi_letzte_runde","arguments":{}}}"#, client: client)
            let runde = ((gassiReply?["result"] as? [String: Any])?["structuredContent"] as? [String: Any])?["runde"] as? [String: Any]
            #expect(runde?["pausen"] as? Int == 1)
            #expect(runde?["pausendauer_min"] as? Int == 10)
            #expect((runde?["wetter"] as? [String: Any])?["temperatur_c"] as? Double == 14.5)
        }
    }

    @Test func privatRoutinenWerdenAusgegeben() throws {
        try withTempStores { env, control in
            let privateStore = PrivateStore(try PrivateDatabase.open(at: Speicher.privat.url(environment: env)))
            try privateStore.setRhythm(.interval(count: 1, unit: .day), for: .tracker(PrivateTracker.psylliumID), today: PrivateDay.string(.now))

            let (client, _) = try control.createClient(name: "Test", allowedDomains: MCPClientRecord.defaultDomains)
            let server = AtlasTools.server(control: control, environment: env)

            let privatReply = server.handle(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"privat","arguments":{"tracker":"flohsamen"}}}"#, client: client)
            let privatStructured = (privatReply?["result"] as? [String: Any])?["structuredContent"] as? [String: Any]
            let routinen = privatStructured?["routinen"] as? [[String: Any]] ?? []
            #expect(routinen.count == 1)
            #expect(routinen.first?["ziel"] as? String == "Flohsamenschalen")
        }
    }
}
