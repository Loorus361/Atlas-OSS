import Foundation
import Testing
@testable import AtlasMCP
@testable import AtlasMCPControlLogic

@Suite struct MCPControlTests {
    private func makeControl() -> MCPControl {
        MCPControl(directory: FileManager.default.temporaryDirectory.appending(path: "atlas-mcp-\(UUID().uuidString)"))
    }

    private func call(_ server: inout MCPServer, arguments: String = "{}") -> [String: Any]? {
        let line = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"test","arguments":\#(arguments)}}"#
        return server.handle(line)?["result"] as? [String: Any]
    }

    @Test func ausgeschaltetLiestKeineDatenUndProtokolliertDieAblehnung() throws {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        nonisolated(unsafe) var runs = 0
        var server = MCPServer(name: "t", version: "1", instructions: "", tools: [
            Tool(name: "test", description: "", properties: ["tage": ["type": "integer"]]) { _ in runs += 1; return ["a": 1] },
        ], control: control)

        try control.setEnabled(false)
        #expect(call(&server)?["isError"] as? Bool == true)
        #expect(runs == 0)
        #expect(control.recentEntries().first?.outcome == .gesperrt)

        try control.setEnabled(true)
        #expect(call(&server, arguments: #"{"tage":7}"#)?["isError"] == nil)
        #expect(runs == 1)
        #expect(control.recentEntries().first?.outcome == .ok)
        #expect(control.recentEntries().first?.arguments == "tage=7")
    }

    private func entry(_ tool: String) -> MCPAccessEntry {
        MCPAccessEntry(time: .now, tool: tool, arguments: nil, client: nil, outcome: .ok)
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
}
