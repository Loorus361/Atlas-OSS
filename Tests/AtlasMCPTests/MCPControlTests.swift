import Foundation
import Testing
@testable import AtlasMCPLogic

@Suite struct MCPControlTests {
    private func makeControl() -> MCPControl {
        MCPControl(directory: FileManager.default.temporaryDirectory.appending(path: "atlas-mcp-\(UUID().uuidString)"))
    }

    private func call(_ server: MCPServer, name: String = "test", arguments: String = "{}", client: MCPClientRecord? = nil) -> [String: Any]? {
        let line = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\#(name)","arguments":\#(arguments)}}"#
        return server.handle(line, client: client)?["result"] as? [String: Any]
    }

    @Test func ausgeschaltetLiestKeineDatenUndProtokolliertDieAblehnung() throws {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        nonisolated(unsafe) var runs = 0
        let server = MCPServer(name: "t", version: "1", instructions: "", tools: [
            Tool(name: "test", description: "", properties: ["tage": ["type": "integer"]]) { _ in runs += 1; return ["a": 1] },
        ], control: control)

        try control.setEnabled(false)
        #expect(call(server)?["isError"] as? Bool == true)
        #expect(runs == 0)
        #expect(control.recentEntries().first?.outcome == .gesperrt)

        try control.setEnabled(true)
        let reply = call(server, arguments: #"{"tage":7}"#)
        #expect(reply?["isError"] == nil)
        #expect((reply?["structuredContent"] as? [String: Any])?["a"] as? Int == 1)
        #expect(runs == 1)
        #expect(control.recentEntries().first?.outcome == .ok)
        #expect(control.recentEntries().first?.arguments == "tage=7")
    }

    @Test func waehrendDerAbfrageAusgeschaltetGibtKeineDatenHeraus() throws {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        let server = MCPServer(name: "t", version: "1", instructions: "", tools: [
            Tool(name: "test", description: "") { _ in try control.setEnabled(false); return ["geheim": 1] },
        ], control: control)
        let reply = call(server)
        #expect(reply?["isError"] as? Bool == true)
        #expect(!"\(reply ?? [:])".contains("geheim"))
        #expect(control.recentEntries().first?.outcome == .gesperrt)
    }

    @Test func ohneProtokollKeineDaten() throws {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        try Data().write(to: control.directory) // Datei statt Ordner: Das Protokoll lässt sich nicht schreiben.
        let server = MCPServer(name: "t", version: "1", instructions: "", tools: [
            Tool(name: "test", description: "") { _ in ["geheim": 1] },
        ], control: control)
        let reply = call(server)
        #expect(reply?["isError"] as? Bool == true)
        #expect(!"\(reply ?? [:])".contains("geheim"))
    }

    @Test func jederPruefspeicherBekommtEigenenOrdner() {
        let home = URL(fileURLWithPath: "/Users/x")
        #expect(!MCPControl.standard(environment: [:], home: home).isTestInstance)
        for key in ["ATLAS_TEST_STORE", "ATLAS_ROSIE_STORE", "ATLAS_NOTES_STORE"] {
            let control = MCPControl.standard(environment: [key: "/private/tmp/a"], home: home)
            #expect(control.isTestInstance)
            #expect(control.directory.path == "/private/tmp/a-mcp")
        }
    }

    private func entry(_ tool: String) -> MCPAccessEntry {
        MCPAccessEntry(time: .now, tool: tool, arguments: nil, outcome: .ok)
    }

    @Test func kaputteZeilenWerdenUebersprungen() throws {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        control.record(entry("alt"))
        let handle = try FileHandle(forWritingTo: control.directory.appending(path: "zugriffe.jsonl"))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("kaputt\n".utf8))
        try handle.close()
        control.record(entry("neu"))
        #expect(control.recentEntries().map(\.tool) == ["neu", "alt"])
    }

    @Test func beimUeberlaufBleibtDieJuengsteGenerationLesbar() {
        var control = makeControl()
        control.maxLogBytes = 400
        defer { try? FileManager.default.removeItem(at: control.directory) }
        for number in 0..<12 { control.record(entry("\(number)")) }
        let tools = control.recentEntries().compactMap { Int($0.tool) }
        #expect(tools.first == 11)
        #expect(tools.count > 2 && tools.count < 12)
        #expect(tools == tools.sorted(by: >))
    }

    @Test func zugangsschluesselBleibtGleichUndIstGeschuetzt() throws {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        let token = try control.accessToken()
        #expect(token.count == 64)
        #expect(try control.accessToken() == token)
        let file = control.directory.appending(path: "zugang").path
        #expect(try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int == 0o600)
    }

    @Test func clientsWerdenGehashtGespeichertUndEinzelnVerwaltet() throws {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }

        let (client, token) = try control.createClient(name: "T3 Code", allowedDomains: [.rosie, .gassi])
        #expect(token.count == 64)
        let rawClients = try String(contentsOf: control.directory.appending(path: "clients.json"), encoding: .utf8)
        #expect(!rawClients.contains(token))
        #expect(rawClients.contains(MCPControl.hashToken(token)))
        #expect(control.authenticate(token: token)?.id == client.id)
        #expect(control.authenticate(token: "falsch") == nil)

        try control.setClientEnabled(client.id, enabled: false)
        #expect(control.authenticate(token: token)?.isEnabled == false)

        try control.revokeClient(client.id)
        #expect(control.authenticate(token: token) == nil)
        #expect(control.clients().isEmpty)
    }

    @Test func alterSchluesselWirdAlsLegacyClientUebernommenOhneGesundheit() throws {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        let legacyToken = try control.accessToken()
        let matched = control.authenticate(token: legacyToken)
        #expect(matched?.authKind == .legacy)
        #expect(matched?.allowedDomains == MCPClientRecord.defaultDomains)
        #expect(matched?.allowedDomains.contains(.gesundheit) == false)

        // Widerruf des Alt-Clients löscht auch die Klartext-Datei `zugang`.
        try control.revokeClient(matched!.id)
        #expect(!FileManager.default.fileExists(atPath: control.directory.appending(path: "zugang").path))
        #expect(control.authenticate(token: legacyToken) == nil)
    }

    @Test func bereichsbeschraenkungUndWiderrufWaehrendAbfrageWirkenSofort() throws {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        let (client, _) = try control.createClient(name: "Nur Rosie", allowedDomains: [.rosie, .gassi])
        let server = MCPServer(name: "t", version: "1", instructions: "", tools: [
            Tool(name: "rosie_test", title: "Rosie", description: "", domain: .rosie) { _ in ["ok": true] },
            Tool(name: "gesundheit_test", title: "Gesundheit", description: "", domain: .gesundheit) { _ in ["geheim": true] },
            Tool(name: "uebergreifend_test", title: "Übergreifend", description: "", domain: nil) { _, _ in
                try control.updateClient(client.id, allowedDomains: [.rosie])
                return ["geheim": "gassi"]
            },
            Tool(name: "widerruf_test", title: "Widerruf", description: "", domain: .rosie) { _ in
                try control.revokeClient(client.id)
                return ["geheim": true]
            },
        ], control: control)

        // tools/list zeigt nur freigegebene Werkzeuge.
        let listReply = server.handle(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#, client: client)?["result"] as? [String: Any]
        let listed = (listReply?["tools"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        #expect(listed == ["rosie_test", "uebergreifend_test", "widerruf_test"])

        // Direktaufruf auf gesperrten Bereich wird abgelehnt.
        let deniedHealth = call(server, name: "gesundheit_test", client: client)
        #expect(deniedHealth?["isError"] as? Bool == true)
        #expect(control.recentEntries().first?.outcome == .gesperrt)
        #expect(control.recentEntries().first?.clientName == "Nur Rosie")

        // Freigegebener Bereich klappt.
        let allowed = call(server, name: "rosie_test", client: client)
        #expect(allowed?["isError"] == nil)

        // Bereichsentzug mitten in einem bereichsübergreifenden Werkzeug hält die Antwort zurück.
        let narrowed = call(server, name: "uebergreifend_test", client: client)
        #expect(narrowed?["isError"] as? Bool == true)
        #expect(!"\(narrowed ?? [:])".contains("geheim"))

        // Widerruf während der Abfrage hält die Antwort zurück.
        let revoked = call(server, name: "widerruf_test", client: client)
        #expect(revoked?["isError"] as? Bool == true)
        #expect(!"\(revoked ?? [:])".contains("geheim"))
    }

    @Test func protokollLeerenEntferntAlleEintraege() throws {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        control.record(entry("eins"))
        #expect(control.recentEntries().count == 1)
        try control.clearLog()
        #expect(control.recentEntries().isEmpty)
    }

    @Test func pruefinstanzFaelltNieAufEchteDatenZurueck() {
        for environment in [["ATLAS_CLOUD_STORE": "/private/tmp/c"], ["ATLAS_NOTES_STORE": "/private/tmp/n"], ["ATLAS_HEALTH_STORE": "/private/tmp/h"], ["ATLAS_MCP_DIR": "/private/tmp/m"]] {
            for store in Speicher.allCases {
                #expect(!FileManager.default.fileExists(atPath: store.url(environment: environment).path))
                #expect(!store.url(environment: environment).path.contains("Application Support"))
            }
        }
        #expect(Speicher.rosie.url(environment: [:]).path.hasSuffix("Application Support/Rosie/rosie.sqlite"))
        #expect(Speicher.gesundheit.url(environment: [:]).path.hasSuffix("Application Support/Gesundheit/gesundheit.sqlite"))
    }

    @Test func betaLiestNieDieEchtenDatenbanken() {
        for store in Speicher.allCases {
            #expect(store.url(environment: ["ATLAS_TEST_STORE": "/private/tmp/a"]).path.hasPrefix("/private/tmp/a."))
        }
    }
}
