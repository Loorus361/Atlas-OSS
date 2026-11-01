import Foundation

struct MCPHTTPRequest {
    let method: String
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

    var serialized: Data {
        let reason = [200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
                      405: "Method Not Allowed", 413: "Content Too Large", 415: "Unsupported Media Type",
                      431: "Request Header Fields Too Large", 501: "Not Implemented"][status] ?? "Error"
        var lines = ["HTTP/1.1 \(status) \(reason)", "Content-Length: \(body.count)", "Connection: close"]
        if let contentType { lines.append("Content-Type: \(contentType)") }
        lines += extraHeaders.map { "\($0.0): \($0.1)" }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8) + body
    }
}

/// Liest HTTP/1.1 aus den bisher empfangenen Bytes. Nur was der MCP-Weg „Streamable HTTP“ braucht: eine Anfrage je
/// Verbindung mit fester Länge, die Antwort als einfaches JSON (kein Dauerkanal).
enum MCPHTTPParser {
    enum Result {
        case incomplete
        case complete(MCPHTTPRequest)
        case rejected(status: Int)
    }

    static let maxHeaderBytes = 16 * 1024
    static let maxBodyBytes = 1024 * 1024

    static func parse(_ data: Data) -> Result {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
            return data.count > maxHeaderBytes ? .rejected(status: 431) : .incomplete
        }
        guard end.lowerBound - data.startIndex <= maxHeaderBytes else { return .rejected(status: 431) }
        guard let head = String(data: data[data.startIndex..<end.lowerBound], encoding: .utf8) else { return .rejected(status: 400) }
        var lines = head.components(separatedBy: "\r\n")
        let start = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false)
        guard start.count == 3, start[2] == "HTTP/1.1" else { return .rejected(status: 400) }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .rejected(status: 400) }
            let name = line[..<colon].lowercased()
            // Doppelte Angaben wären mehrdeutig (z. B. zwei Hosts oder Längen).
            guard headers[name] == nil else { return .rejected(status: 400) }
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard headers["transfer-encoding"] == nil else { return .rejected(status: 501) }
        var length = 0
        if let value = headers["content-length"] {
            guard let parsed = Int(value), parsed >= 0 else { return .rejected(status: 400) }
            length = parsed
        }
        guard length <= maxBodyBytes else { return .rejected(status: 413) }
        let bodyStart = end.upperBound
        guard data.endIndex - bodyStart >= length else { return .incomplete }
        return .complete(MCPHTTPRequest(method: String(start[0]), path: String(start[1]), headers: headers,
                                        body: Data(data[bodyStart..<(bodyStart + length)])))
    }
}

/// Wer darf fragen, und was geht an den MCP-Server. Host und Origin wehren Webseiten ab, die den lokalen Server über den
/// Browser ansprechen wollen; der Zugangsschlüssel wehrt alle ab, die ihn nicht kennen.
struct MCPHTTPGate: Sendable {
    let token: String
    let port: UInt16
    let server: MCPServer
    private let badKeyLog = MCPLogThrottle()

    func respond(to request: MCPHTTPRequest) -> MCPHTTPResponse {
        let hosts = ["127.0.0.1:\(port)", "localhost:\(port)"]
        guard let host = request.headers["host"], hosts.contains(host.lowercased()) else { return MCPHTTPResponse(status: 403) }
        if let origin = request.headers["origin"], !hosts.map({ "http://\($0)" }).contains(origin.lowercased()) {
            return MCPHTTPResponse(status: 403)
        }
        guard request.path == "/mcp" else { return MCPHTTPResponse(status: 404) }
        guard authorized(request.headers["authorization"]) else {
            if badKeyLog.allowed(at: .now) {
                server.control.record(MCPAccessEntry(time: .now, tool: MCPAccessEntry.badKeyTool, arguments: nil, outcome: .gesperrt))
            }
            return MCPHTTPResponse(status: 401, extraHeaders: [("WWW-Authenticate", "Bearer")])
        }
        guard request.method == "POST" else {
            return MCPHTTPResponse(status: 405, extraHeaders: [("Allow", "POST")])
        }
        let type = request.headers["content-type"]?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased()
        guard type == "application/json" else { return MCPHTTPResponse(status: 415) }
        guard let reply = server.handle(String(decoding: request.body, as: UTF8.self)) else {
            return MCPHTTPResponse(status: 202) // Benachrichtigung: keine Antwort vorgesehen.
        }
        return MCPHTTPResponse(status: 200, body: Data(JSONText.string(reply).utf8), contentType: "application/json")
    }

    /// Vergleich ohne frühen Abbruch, damit die Antwortzeit nichts über den Schlüssel verrät.
    private func authorized(_ header: String?) -> Bool {
        guard let header else { return false }
        let given = Array(header.utf8), expected = Array("Bearer \(token)".utf8)
        guard given.count == expected.count else { return false }
        return zip(given, expected).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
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
