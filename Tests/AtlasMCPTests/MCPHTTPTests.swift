import Foundation
import Testing
@testable import AtlasMCPLogic

@Suite struct MCPHTTPTests {
    private func makeControl() -> MCPControl {
        MCPControl(directory: FileManager.default.temporaryDirectory.appending(path: "atlas-mcp-\(UUID().uuidString)"))
    }

    private func gate(_ control: MCPControl, token: String? = "geheim", port: UInt16 = 47999) -> MCPHTTPGate {
        MCPHTTPGate(token: token, port: port, server: MCPServer(name: "t", version: "3.0", instructions: "", tools: [
            Tool(name: "test", title: "Test", description: "") { _ in ["wert": 1] },
        ], control: control))
    }

    private func request(host: String = "127.0.0.1:47999", origin: String? = nil, authorization: String? = "Bearer geheim",
                         method: String = "POST", path: String = "/mcp", extra: [String: String] = [:],
                         body: String = #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#) -> MCPHTTPRequest {
        var headers = ["host": host, "content-type": "application/json"]
        headers["origin"] = origin
        headers["authorization"] = authorization
        for (key, value) in extra { headers[key] = value }
        return MCPHTTPRequest(method: method, path: path, headers: headers, body: Data(body.utf8))
    }

    @Test func nurMitSchluesselUndLokalerAdresseInklIPv6() {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        let gate = gate(control)
        #expect(gate.respond(to: request()).status == 200)
        #expect(gate.respond(to: request(host: "localhost:47999")).status == 200)
        #expect(gate.respond(to: request(host: "[::1]:47999", origin: "http://[::1]:47999")).status == 200)
        #expect(gate.respond(to: request(authorization: "bearer geheim")).status == 200)
        #expect(gate.respond(to: request(authorization: nil)).status == 401)
        #expect(gate.respond(to: request(authorization: "Bearer falsch")).status == 401)
        #expect(control.recentEntries().first?.tool == MCPAccessEntry.badKeyTool)
        // Eine Webseite, die per DNS-Trick auf den Mac zeigt, oder ein Aufruf aus dem Browser.
        #expect(gate.respond(to: request(host: "boese.example:47999")).status == 403)
        #expect(gate.respond(to: request(origin: "https://boese.example")).status == 403)
        #expect(gate.respond(to: request(method: "GET")).status == 405)
        #expect(gate.respond(to: request(path: "/anderes")).status == 404)
        // Protokollversion & Accept.
        #expect(gate.respond(to: request(extra: ["mcp-protocol-version": "2025-11-25"])).status == 200)
        #expect(gate.respond(to: request(extra: ["mcp-protocol-version": "1999-01-01"])).status == 400)
        #expect(gate.respond(to: request(extra: ["accept": "application/json, text/event-stream"])).status == 200)
        #expect(gate.respond(to: request(extra: ["accept": "text/event-stream"])).status == 406)
        // Client-Antwort (JSON-RPC result ohne method) → 202.
        #expect(gate.respond(to: request(body: #"{"jsonrpc":"2.0","id":9,"result":{}}"#)).status == 202)
        // Selbsttest-Schlüssel erlaubt `tools/list`, aber niemals `tools/call`.
        let selfTestGate = MCPHTTPGate(selfTestToken: "probe", port: 47999, server: MCPServer(name: "t", version: "3.0", instructions: "", tools: [
            Tool(name: "test", title: "Test", description: "") { _ in ["geheim": 1] },
        ], control: control))
        let probeList = selfTestGate.respond(to: request(authorization: "Bearer probe", body: #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#))
        #expect(probeList.status == 200)
        let probeCall = selfTestGate.respond(to: request(authorization: "Bearer probe", body: #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"test"}}"#))
        #expect(probeCall.status == 200 && !String(decoding: probeCall.body, as: UTF8.self).contains("geheim") && String(decoding: probeCall.body, as: UTF8.self).contains("-32601"))
    }

    @Test func fehlversucheVerdraengenKeineEchtenZugriffe() {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        let gate = gate(control)
        for _ in 0..<50 { #expect(gate.respond(to: request(authorization: "Bearer falsch")).status == 401) }
        #expect(control.recentEntries().count == 1)
    }

    @Test func parserFaltetListenHeaderDekodiertChunkedUndNormalisiertPfad() {
        func status(_ text: String) -> Int? {
            if case .rejected(let status) = MCPHTTPParser.parse(Data(text.utf8)) { return status }
            return nil
        }
        // Singleton-Header doppelt → 400.
        #expect(status("POST /mcp HTTP/1.1\r\nHost: a\r\nHost: b\r\n\r\n") == 400)
        // Content-Length + Transfer-Encoding zusammen → 400 (RFC 9112 §6.1).
        #expect(status("POST /mcp HTTP/1.1\r\nContent-Length: 4\r\nTransfer-Encoding: chunked\r\n\r\n") == 400)
        // Content-Length mit Vorzeichen oder nicht-ASCII-Ziffern → 400.
        #expect(status("POST /mcp HTTP/1.1\r\nContent-Length: +5\r\n\r\nhello") == 400)
        // Zu lange Chunk-Erweiterung → 400; zu große Trailer → 431.
        let hugeExt = "POST /mcp HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n1;" + String(repeating: "a", count: 1100) + "\r\nx\r\n0\r\n\r\n"
        #expect(status(hugeExt) == 400)
        let hugeTrailer = "POST /mcp HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n0\r\nX-Big: " + String(repeating: "b", count: MCPHTTPParser.maxHeaderBytes + 10) + "\r\n\r\n"
        #expect(status(hugeTrailer) == 431)
        // Nicht unterstütztes Transfer-Encoding → 501.
        #expect(status("POST /mcp HTTP/1.1\r\nTransfer-Encoding: gzip\r\n\r\n") == 501)
        #expect(status("POST /mcp HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n") == 413)

        // Mehrfache Listen-Header (Accept) werden nach RFC 9110 gefaltet; Pfad mit Slash/Query normalisiert.
        let multi = "POST /mcp/?foo=1 HTTP/1.1\r\nHost: 127.0.0.1:47821\r\nAccept: application/json\r\nAccept: text/event-stream\r\nContent-Length: 2\r\n\r\n{}"
        if case .complete(let parsed) = MCPHTTPParser.parse(Data(multi.utf8)) {
            #expect(parsed.path == "/mcp")
            #expect(parsed.headers["accept"] == "application/json, text/event-stream")
            #expect(String(decoding: parsed.body, as: UTF8.self) == "{}")
        } else {
            Issue.record("Mehrfache Accept-Header und Pfadnormalisierung müssen akzeptiert werden")
        }

        // Chunked Body wird sauber dekodiert.
        let chunked = "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1:47821\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n6\r\n world\r\n0\r\n\r\n"
        if case .complete(let parsed) = MCPHTTPParser.parse(Data(chunked.utf8)) {
            #expect(String(decoding: parsed.body, as: UTF8.self) == "hello world")
        } else {
            Issue.record("Chunked Request-Body muss dekodiert werden")
        }

        if case .incomplete = MCPHTTPParser.parse(Data("POST /mcp HTTP/1.1\r\nContent-Length: 5\r\n\r\nab".utf8)) {} else {
            Issue.record("Unvollständiger Inhalt muss auf den Rest warten")
        }
    }

    /// Der ganze Weg über einen echten lokalen Port mit benannten Client-Schlüsseln, Annotations und Pausieren/Widerrufen.
    @Test func ablaufUeberDenPortMitClients() async throws {
        let control = makeControl()
        defer { try? FileManager.default.removeItem(at: control.directory) }
        let (client, token) = try control.createClient(name: "T3 Code", allowedDomains: MCPClientRecord.allDomains)
        let port = UInt16.random(in: 48000...48999)
        let listener = MCPListener(gate: gate(control, token: nil, port: port))
        defer { listener.stop() }
        let started: MCPListener.State = await withCheckedContinuation { continuation in
            let once = Once()
            listener.start { state in if once.first() { continuation.resume(returning: state) } }
        }
        guard case .running = started else { Issue.record("Start: \(started)"); return }

        func post(_ body: String, token: String, host: String = "127.0.0.1") async throws -> (Int, String) {
            var request = URLRequest(url: URL(string: "http://\(host):\(port)/mcp")!)
            request.httpMethod = "POST"
            request.httpBody = Data(body.utf8)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            return ((response as! HTTPURLResponse).statusCode, String(decoding: data, as: UTF8.self))
        }

        // Initialize erfasst clientInfo und liefert 2025-11-25.
        let initReq = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","clientInfo":{"name":"T3 Code","version":"1.2"}}}"#
        let initReply = try await post(initReq, token: token)
        #expect(initReply.0 == 200 && initReply.1.contains("2025-11-25"))
        #expect(control.client(id: client.id)?.lastClientAgent == "T3 Code 1.2")

        // tools/list enthält readOnlyHint-Annotations.
        let listReply = try await post(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#, token: token)
        #expect(listReply.0 == 200 && listReply.1.contains("readOnlyHint"))

        let call = #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"test"}}"#
        #expect(try await post(call, token: "falsch").0 == 401)
        let answer = try await post(call, token: token)
        #expect(answer.0 == 200 && answer.1.contains("wert") && answer.1.contains("structuredContent"))
        #expect(try await post(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#, token: token).0 == 202)
        #expect(control.recentEntries().first?.clientName == "T3 Code")

        // Pausierter Client → 403, widerrufener Client → 401.
        try control.setClientEnabled(client.id, enabled: false)
        #expect(try await post(call, token: token).0 == 403)
        try control.revokeClient(client.id)
        #expect(try await post(call, token: token).0 == 401)
    }
}

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func first() -> Bool { lock.withLock { defer { done = true }; return !done } }
}
