import Foundation
import Testing
@testable import AtlasMCPLogic

@Suite struct MCPHTTPTests {
    private func makeControl() -> MCPControl {
        MCPControl(directory: FileManager.default.temporaryDirectory.appending(path: "atlas-mcp-\(UUID().uuidString)"))
    }

    private func gate(_ control: MCPControl, port: UInt16 = 47999) -> MCPHTTPGate {
        MCPHTTPGate(token: "geheim", port: port, server: MCPServer(name: "t", version: "1", instructions: "", tools: [
            Tool(name: "test", description: "") { _ in ["wert": 1] },
        ], control: control))
    }

    private func request(host: String = "127.0.0.1:47999", origin: String? = nil, authorization: String? = "Bearer geheim",
                         method: String = "POST", path: String = "/mcp") -> MCPHTTPRequest {
        var headers = ["host": host, "content-type": "application/json"]
        headers["origin"] = origin
        headers["authorization"] = authorization
        return MCPHTTPRequest(method: method, path: path, headers: headers,
                              body: Data(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#.utf8))
    }

    @Test func nurMitSchluesselUndLokalerAdresse() {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        let gate = gate(control)
        #expect(gate.respond(to: request()).status == 200)
        #expect(gate.respond(to: request(authorization: nil)).status == 401)
        #expect(gate.respond(to: request(authorization: "Bearer falsch")).status == 401)
        #expect(control.recentEntries().first?.tool == MCPAccessEntry.badKeyTool)
        // Eine Webseite, die per DNS-Trick auf den Mac zeigt, oder ein Aufruf aus dem Browser.
        #expect(gate.respond(to: request(host: "boese.example:47999")).status == 403)
        #expect(gate.respond(to: request(origin: "https://boese.example")).status == 403)
        #expect(gate.respond(to: request(method: "GET")).status == 405)
        #expect(gate.respond(to: request(path: "/anderes")).status == 404)
    }

    @Test func fehlversucheVerdraengenKeineEchtenZugriffe() {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        let gate = gate(control)
        for _ in 0..<50 { #expect(gate.respond(to: request(authorization: "Bearer falsch")).status == 401) }
        #expect(control.recentEntries().count == 1)
    }

    @Test func parserLehntMehrdeutigesUndZuGrossesAb() {
        func status(_ text: String) -> Int? {
            if case .rejected(let status) = MCPHTTPParser.parse(Data(text.utf8)) { return status }
            return nil
        }
        #expect(status("POST /mcp HTTP/1.1\r\nHost: a\r\nHost: b\r\n\r\n") == 400)
        #expect(status("POST /mcp HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n") == 501)
        #expect(status("POST /mcp HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n") == 413)
        if case .incomplete = MCPHTTPParser.parse(Data("POST /mcp HTTP/1.1\r\nContent-Length: 5\r\n\r\nab".utf8)) {} else {
            Issue.record("Unvollständiger Inhalt muss auf den Rest warten")
        }
    }

    /// Der ganze Weg über einen echten lokalen Port, wie ihn Claude benutzt.
    @Test func ablaufUeberDenPort() async throws {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        let port = UInt16.random(in: 48000...48999)
        let listener = MCPListener(gate: gate(control, port: port))
        defer { listener.stop() }
        let started: MCPListener.State = await withCheckedContinuation { continuation in
            let once = Once()
            listener.start { state in if once.first() { continuation.resume(returning: state) } }
        }
        guard case .running = started else { Issue.record("Start: \(started)"); return }

        func post(_ body: String, token: String = "geheim") async throws -> (Int, String) {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/mcp")!)
            request.httpMethod = "POST"
            request.httpBody = Data(body.utf8)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            return ((response as! HTTPURLResponse).statusCode, String(decoding: data, as: UTF8.self))
        }
        let call = #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"test"}}"#
        #expect(try await post(call, token: "falsch").0 == 401)
        let answer = try await post(call)
        #expect(answer.0 == 200 && answer.1.contains("wert"))
        #expect(try await post(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#).0 == 202)
        #expect(control.recentEntries().first?.outcome == .ok)
    }
}

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func first() -> Bool { lock.withLock { defer { done = true }; return !done } }
}
