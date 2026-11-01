import Foundation
import Testing
@testable import AtlasMCPLogic

@Suite struct MCPControlTests {
    private func makeControl() -> MCPControl {
        MCPControl(directory: FileManager.default.temporaryDirectory.appending(path: "atlas-mcp-\(UUID().uuidString)"))
    }

    private func call(_ server: MCPServer, arguments: String = "{}") -> [String: Any]? {
        let line = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"test","arguments":\#(arguments)}}"#
        return server.handle(line)?["result"] as? [String: Any]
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
        #expect(call(server, arguments: #"{"tage":7}"#)?["isError"] == nil)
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

    @Test func pruefinstanzFaelltNieAufEchteDatenZurueck() {
        for environment in [["ATLAS_NOTES_STORE": "/private/tmp/n"], ["ATLAS_HEALTH_STORE": "/private/tmp/h"], ["ATLAS_MCP_DIR": "/private/tmp/m"]] {
            for store in Speicher.allCases where !(store == .notizen && environment["ATLAS_NOTES_STORE"] != nil) {
                #expect(!FileManager.default.fileExists(atPath: store.url(environment: environment).path))
                #expect(!store.url(environment: environment).path.contains("Application Support"))
            }
        }
        #expect(Speicher.notizen.url(environment: ["ATLAS_NOTES_STORE": "/private/tmp/n"]).path == "/private/tmp/n")
        #expect(Speicher.rosie.url(environment: [:]).path.hasSuffix("Application Support/Rosie/rosie.sqlite"))
    }

    @Test func betaLiestNieDieEchtenDatenbanken() {
        for store in Speicher.allCases {
            #expect(store.url(environment: ["ATLAS_TEST_STORE": "/private/tmp/a"]).path.hasPrefix("/private/tmp/a."))
        }
    }
}
