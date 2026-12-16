import Foundation

struct MCPHTTPRequest {
    let method: String
    /// Normalisierter Pfad ohne Query-String (z. B. `/mcp`).
    let path: String
    /// Namen in Kleinschreibung.
    let headers: [String: String]
    let body: Data
}

struct MCPHTTPResponse {
    let status: Int
    var body = Data()
    var contentType: String?
    var extraHeaders: [(String, String)] = []

    static func jsonError(status: Int, message: String, extraHeaders: [(String, String)] = []) -> MCPHTTPResponse {
        let payload = JSONText.string(["error": message])
        return MCPHTTPResponse(
            status: status,
            body: Data(payload.utf8),
            contentType: "application/json; charset=utf-8",
            extraHeaders: [("Cache-Control", "no-store")] + extraHeaders
        )
    }

    var serialized: Data {
        let reason = [
            200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden",
            404: "Not Found", 405: "Method Not Allowed", 406: "Not Acceptable", 413: "Content Too Large",
            415: "Unsupported Media Type", 431: "Request Header Fields Too Large",
            501: "Not Implemented", 503: "Service Unavailable",
        ][status] ?? "Error"
        var lines = ["HTTP/1.1 \(status) \(reason)", "Content-Length: \(body.count)", "Connection: close"]
        if let contentType { lines.append("Content-Type: \(contentType)") }
        lines += extraHeaders.map { "\($0.0): \($0.1)" }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8) + body
    }
}

/// Liest HTTP/1.1 aus den bisher empfangenen Bytes (feste Länge sowie `Transfer-Encoding: chunked`).
enum MCPHTTPParser {
    enum Result {
        case incomplete
        case complete(MCPHTTPRequest)
        case rejected(status: Int)
    }

    static let maxHeaderBytes = 16 * 1024
    static let maxBodyBytes = 1024 * 1024
    static let maxChunkLineBytes = 1024
    static let maxRawRequestBytes = maxHeaderBytes + maxBodyBytes + 64 * 1024

    /// Sicherheitskritische Einzel-Header dürfen nie mehrfach auftreten (RFC 9112 / Request-Smuggling-Schutz).
    private static let singletonHeaders: Set<String> = [
        "host", "content-length", "transfer-encoding", "authorization",
        "origin", "content-type", "mcp-session-id", "mcp-protocol-version",
    ]

    static func parse(_ data: Data) -> Result {
        guard data.count <= maxRawRequestBytes else { return .rejected(status: 413) }
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
            return data.count > maxHeaderBytes ? .rejected(status: 431) : .incomplete
        }
        guard end.lowerBound - data.startIndex <= maxHeaderBytes else { return .rejected(status: 431) }
        guard let head = String(data: data[data.startIndex..<end.lowerBound], encoding: .utf8) else { return .rejected(status: 400) }
        var lines = head.components(separatedBy: "\r\n")
        let start = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false)
        guard start.count == 3, start[2] == "HTTP/1.1" else { return .rejected(status: 400) }
        guard let normalizedPath = normalizePath(String(start[1])) else { return .rejected(status: 400) }

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .rejected(status: 400) }
            let name = line[..<colon].lowercased()
            guard !name.isEmpty, !name.contains(where: \.isWhitespace) else { return .rejected(status: 400) }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if let existing = headers[name] {
                if singletonHeaders.contains(name) { return .rejected(status: 400) }
                headers[name] = existing + ", " + value
            } else {
                headers[name] = value
            }
        }

        let bodyStart = end.upperBound
        let bodySlice = data[bodyStart...]

        if let te = headers["transfer-encoding"] {
            // RFC 9112 §6.1: Content-Length zusammen mit Transfer-Encoding ablehnen.
            guard headers["content-length"] == nil else { return .rejected(status: 400) }
            guard te.trimmingCharacters(in: .whitespaces).lowercased() == "chunked" else { return .rejected(status: 501) }
            switch parseChunked(bodySlice) {
            case .incomplete: return .incomplete
            case .rejected(let status): return .rejected(status: status)
            case .complete(let decoded):
                return .complete(MCPHTTPRequest(method: String(start[0]), path: normalizedPath, headers: headers, body: decoded))
            }
        }

        var length = 0
        if let value = headers["content-length"] {
            guard !value.isEmpty, value.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }),
                  let parsed = Int(value), parsed >= 0 else { return .rejected(status: 400) }
            length = parsed
        }
        guard length <= maxBodyBytes else { return .rejected(status: 413) }
        guard bodySlice.count >= length else { return .incomplete }
        return .complete(MCPHTTPRequest(
            method: String(start[0]),
            path: normalizedPath,
            headers: headers,
            body: Data(bodySlice.prefix(length))
        ))
    }

    private enum ChunkedResult {
        case incomplete
        case complete(Data)
        case rejected(status: Int)
    }

    private static func parseChunked(_ slice: Data) -> ChunkedResult {
        let crlf = Data("\r\n".utf8)
        var cursor = slice.startIndex
        var output = Data()

        while true {
            guard let lineEnd = slice.range(of: crlf, in: cursor..<slice.endIndex) else {
                return slice.endIndex - cursor > maxChunkLineBytes ? .rejected(status: 400) : .incomplete
            }
            guard lineEnd.lowerBound - cursor <= maxChunkLineBytes else {
                return .rejected(status: 400)
            }
            guard let sizeLine = String(data: slice[cursor..<lineEnd.lowerBound], encoding: .ascii) else {
                return .rejected(status: 400)
            }
            let sizePart = sizeLine.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)[0]
                .trimmingCharacters(in: .whitespaces)
            guard !sizePart.isEmpty, sizePart.count <= 8,
                  sizePart.utf8.allSatisfy({ ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x41 && $0 <= 0x46) || ($0 >= 0x61 && $0 <= 0x66) }),
                  let size = Int(sizePart, radix: 16), size >= 0 else {
                return .rejected(status: 400)
            }
            cursor = lineEnd.upperBound
            if size == 0 {
                // Optionale Trailer bis zur abschließenden Leerzeile strikt auf maxHeaderBytes begrenzen.
                let trailerStart = cursor
                while true {
                    guard let trailerEnd = slice.range(of: crlf, in: cursor..<slice.endIndex) else {
                        return slice.endIndex - trailerStart > maxHeaderBytes ? .rejected(status: 431) : .incomplete
                    }
                    guard trailerEnd.upperBound - trailerStart <= maxHeaderBytes else {
                        return .rejected(status: 431)
                    }
                    if trailerEnd.lowerBound == cursor {
                        return .complete(output)
                    }
                    cursor = trailerEnd.upperBound
                }
            }
            guard output.count + size <= maxBodyBytes else { return .rejected(status: 413) }
            guard slice.endIndex - cursor >= size + 2 else { return .incomplete }
            output.append(slice[cursor..<(cursor + size)])
            let afterChunk = cursor + size
            guard slice[afterChunk] == 0x0D, slice[afterChunk + 1] == 0x0A else {
                return .rejected(status: 400)
            }
            cursor = afterChunk + 2
        }
    }

    private static func normalizePath(_ rawTarget: String) -> String? {
        guard rawTarget.hasPrefix("/") else { return nil }
        let pathPart = rawTarget.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0]
        var path = String(pathPart)
        if path.count > 1, path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }
}

/// Wer darf fragen, und was geht an den MCP-Server. Host und Origin wehren Webseiten (DNS-Rebinding / Browser-CSRF)
/// vor jeder Pfadauswertung ab; jeder Client identifiziert sich über seinen persönlichen Bearer-Schlüssel.
struct MCPHTTPGate: Sendable {
    /// Optionaler fester Schlüssel (nur für isolierte Tests); im Regelbetrieb authentifiziert `server.control`.
    let token: String?
    /// Kurzlebiger interner Prüfschlüssel für „Verbindung testen“ (darf nur `initialize`/`ping`/`tools/list`).
    let selfTestToken: String?
    let port: UInt16
    let server: MCPServer
    private let badKeyLog = MCPLogThrottle()

    init(token: String? = nil, selfTestToken: String? = nil, port: UInt16, server: MCPServer) {
        self.token = token
        self.selfTestToken = selfTestToken
        self.port = port
        self.server = server
    }

    func respond(to request: MCPHTTPRequest) -> MCPHTTPResponse {
        // 1. Host & Origin strikt vor jedem Routing prüfen (IPv4 + IPv6 Loopback).
        let hosts = ["127.0.0.1:\(port)", "localhost:\(port)", "[::1]:\(port)"]
        guard let host = request.headers["host"], hosts.contains(host.lowercased()) else {
            return .jsonError(status: 403, message: "Unzulässiger Host.")
        }
        if let origin = request.headers["origin"], !hosts.map({ "http://\($0)" }).contains(origin.lowercased()) {
            return .jsonError(status: 403, message: "Unzulässiger Origin.")
        }

        // 2. Pfad prüfen.
        guard request.path == "/mcp" else {
            return .jsonError(status: 404, message: "Unbekannter Endpunkt.")
        }

        // 3. Authentifizierung (case-insensitive „Bearer“).
        let caller: MCPServer.Caller
        switch authenticate(request.headers["authorization"]) {
        case .authorized(let authenticated):
            caller = authenticated
        case .paused(let pausedClient):
            return .jsonError(status: 403, message: "Der Zugang „\(pausedClient.name)“ ist in Atlas pausiert.")
        case .unauthorized:
            if badKeyLog.allowed(at: .now) {
                server.control.record(MCPAccessEntry(
                    time: .now,
                    tool: MCPAccessEntry.badKeyTool,
                    arguments: nil,
                    outcome: .gesperrt
                ))
            }
            return .jsonError(status: 401, message: "Gültiger Bearer-Schlüssel erforderlich.",
                              extraHeaders: [("WWW-Authenticate", "Bearer realm=\"Atlas MCP\"")])
        }

        // 4. Methode, Protokollversion, Accept & Content-Type prüfen.
        guard request.method == "POST" else {
            return .jsonError(status: 405, message: "Nur POST wird unterstützt.", extraHeaders: [("Allow", "POST")])
        }
        if let version = request.headers["mcp-protocol-version"]?.trimmingCharacters(in: .whitespaces),
           !version.isEmpty, !MCPServer.protocolVersions.contains(version) {
            return .jsonError(status: 400, message: "Nicht unterstützte MCP-Protocol-Version: \(version)")
        }
        if let accept = request.headers["accept"], !Self.acceptsJSON(accept) {
            return .jsonError(status: 406, message: "Dieser Server antwortet mit application/json.")
        }
        let type = request.headers["content-type"]?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased()
        guard type == "application/json" else {
            return .jsonError(status: 415, message: "Content-Type muss application/json sein.")
        }
        guard let bodyText = String(data: request.body, encoding: .utf8) else {
            return .jsonError(status: 400, message: "Anfrage muss gültiges UTF-8 sein.")
        }

        // 5. JSON-RPC verarbeiten.
        guard let reply = server.handle(bodyText, caller: caller) else {
            return MCPHTTPResponse(status: 202, extraHeaders: [("Cache-Control", "no-store")])
        }
        return MCPHTTPResponse(
            status: 200,
            body: Data(JSONText.string(reply).utf8),
            contentType: "application/json; charset=utf-8",
            extraHeaders: [("Cache-Control", "no-store")]
        )
    }

    private enum AuthOutcome {
        case authorized(MCPServer.Caller)
        case paused(MCPClientRecord)
        case unauthorized
    }

    private func authenticate(_ header: String?) -> AuthOutcome {
        guard let bearer = Self.extractBearerToken(header) else { return .unauthorized }
        if let selfTestToken, !selfTestToken.isEmpty,
           MCPControl.constantTimeEqual(Array(bearer.utf8), Array(selfTestToken.utf8)) {
            return .authorized(.selfTest)
        }
        if let token {
            return MCPControl.constantTimeEqual(Array(bearer.utf8), Array(token.utf8)) ? .authorized(.unrestricted) : .unauthorized
        }
        guard let client = server.control.authenticate(token: bearer) else { return .unauthorized }
        return client.isEnabled ? .authorized(.client(client)) : .paused(client)
    }

    static func extractBearerToken(_ header: String?) -> String? {
        guard let header else { return nil }
        let trimmed = header.trimmingCharacters(in: .whitespaces)
        guard let space = trimmed.firstIndex(where: { $0 == " " || $0 == "\t" }) else { return nil }
        let scheme = trimmed[..<space].lowercased()
        guard scheme == "bearer" else { return nil }
        let value = trimmed[trimmed.index(after: space)...].trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    static func acceptsJSON(_ acceptHeader: String) -> Bool {
        let trimmed = acceptHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let parts = trimmed.split(separator: ",").map { part -> (media: String, rejected: Bool) in
            let segments = part.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            let media = segments.first ?? ""
            let zeroQ = segments.dropFirst().contains { $0 == "q=0" || $0 == "q=0.0" || $0 == "q=0.00" || $0 == "q=0.000" }
            return (media, zeroQ)
        }
        return parts.contains { !$0.rejected && ($0.media == "application/json" || $0.media == "application/*" || $0.media == "*/*") }
    }
}

/// Höchstens ein Eintrag je Minute für Anfragen ohne Schlüssel: Wer den Schlüssel nicht kennt, soll echte Zugriffe nicht
/// aus dem Protokoll drängen können.
private final class MCPLogThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private var last: Date?

    func allowed(at now: Date) -> Bool {
        lock.withLock {
            if let last, now.timeIntervalSince(last) < 60 { return false }
            last = now
            return true
        }
    }
}
