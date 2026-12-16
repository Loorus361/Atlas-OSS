import Foundation

/// Minimaler MCP-Server (JSON-RPC 2.0), unabhängig vom Transportweg (`MCPHTTPGate`).
/// Unterstützt `initialize`, `tools/list`, `tools/call` und `ping` nach Streamable HTTP (2025-03-26 bis 2025-11-25).
struct MCPServer: Sendable {
    enum Caller: Sendable {
        /// Authentifizierter benannter Client aus `clients.json`.
        case client(MCPClientRecord)
        /// Interner Selbsttest der Mac-App: darf nur `initialize`, `ping` und `tools/list`, niemals `tools/call`.
        case selfTest
        /// Ungefilterter direkter Aufruf (nur für isolierte Tests ohne `clients.json`).
        case unrestricted
    }

    let name: String
    let version: String
    let instructions: String
    let tools: [Tool]
    let control: MCPControl
    let environment: [String: String]

    init(name: String, version: String, instructions: String, tools: [Tool],
         control: MCPControl, environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.name = name
        self.version = version
        self.instructions = instructions
        self.tools = tools
        self.control = control
        self.environment = environment
    }

    /// Unterstützte MCP-Versionen (Streamable HTTP), neueste zuerst.
    static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26"]

    /// Bequeme Überladung für Tests und direkte Aufrufe.
    func handle(_ line: String, client: MCPClientRecord? = nil) -> [String: Any]? {
        handle(line, caller: client.map(Caller.client) ?? .unrestricted)
    }

    /// Antwort auf eine Nachricht oder `nil` bei Benachrichtigungen / Client-Antworten (HTTP 202).
    func handle(_ line: String, caller: Caller) -> [String: Any]? {
        guard let data = line.data(using: .utf8), let parsed = try? JSONSerialization.jsonObject(with: data) else {
            return error(id: NSNull(), code: -32700, message: "Ungültiges JSON")
        }
        guard let message = parsed as? [String: Any] else {
            return error(id: NSNull(), code: -32600, message: "Ungültige Anfrage")
        }
        // JSON-RPC 2.0 Benachrichtigung (keine ID, gültige Methode).
        guard let rawID = message["id"] else {
            if message["jsonrpc"] as? String == "2.0", message["method"] is String {
                return nil
            }
            return error(id: NSNull(), code: -32600, message: "Ungültige Anfrage")
        }
        let validID = rawID is String || (rawID as? NSNumber).map { CFGetTypeID($0) != CFBooleanGetTypeID() } == true
        let id: Any = validID ? rawID : NSNull()
        guard validID, message["jsonrpc"] as? String == "2.0" else {
            return error(id: id, code: -32600, message: "Ungültige Anfrage")
        }
        // Client-Antworten (ID + result/error ohne method) mit HTTP 202 annehmen.
        guard let method = message["method"] as? String else {
            if message["method"] == nil, (message["result"] != nil || message["error"] != nil) {
                return nil
            }
            return error(id: id, code: -32600, message: "Ungültige Anfrage")
        }
        let params: [String: Any]
        switch message["params"] {
        case nil, is NSNull: params = [:]
        case let value as [String: Any]: params = value
        default: return error(id: id, code: -32602, message: "„params“ muss ein Objekt sein")
        }

        let clientRecord: MCPClientRecord? = if case .client(let record) = caller { record } else { nil }

        switch method {
        case "initialize":
            if let clientRecord {
                control.touchClient(clientRecord.id, agent: Self.clientAgent(from: params))
            }
            let requested = params["protocolVersion"] as? String
            let negotiated = requested.flatMap { Self.protocolVersions.contains($0) ? $0 : nil } ?? Self.protocolVersions[0]
            return result(id: id, [
                "protocolVersion": negotiated,
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": name, "version": self.version],
                "instructions": instructions,
            ])
        case "ping":
            return result(id: id, [:])
        case "tools/list":
            let allowed: Set<Speicher> = switch caller {
            case .client(let record): control.client(id: record.id)?.allowedDomains ?? []
            case .selfTest, .unrestricted: Set(Speicher.allCases)
            }
            let visible = tools.filter { tool in
                guard let domain = tool.domain else { return true }
                return allowed.contains(domain)
            }
            return result(id: id, ["tools": visible.map(\.listing)])
        case "tools/call":
            if case .selfTest = caller {
                return error(id: id, code: -32601, message: "Selbsttest erlaubt keine Werkzeugaufrufe.")
            }
            guard let toolName = params["name"] as? String, let tool = tools.first(where: { $0.name == toolName }) else {
                return error(id: id, code: -32602, message: "Unbekanntes Werkzeug")
            }
            let arguments: [String: Any]
            switch params["arguments"] {
            case nil, is NSNull: arguments = [:]
            case let value as [String: Any]: arguments = value
            default: return error(id: id, code: -32602, message: "„arguments“ muss ein Objekt sein")
            }
            // Globaler Schalter, frischer Client-Status und Bereichsrecht vor der Ausführung prüfen.
            let preCheck = evaluateAccess(for: tool, client: clientRecord, requiredDomains: nil)
            let grantedDomains: Set<Speicher>
            let activeClient: MCPClientRecord?
            switch preCheck {
            case .denied(let reason):
                return denied(id: id, tool, arguments, client: clientRecord, reason: reason)
            case .allowed(let freshClient, let domains):
                activeClient = freshClient
                grantedDomains = domains
            }
            // Unbekannte Parameter abweisen statt still den Standardzeitraum abzufragen.
            if let unknown = arguments.keys.sorted().first(where: { tool.properties[$0] == nil }) {
                let message = "Unbekannter Parameter „\(unknown)“."
                log(tool, arguments, .fehler, client: activeClient, errorDetail: message)
                return result(id: id, ["content": [["type": "text", "text": message]], "isError": true])
            }
            let started = ContinuousClock.now
            let context = MCPCallContext(
                allowedDomains: grantedDomains,
                includeFilePaths: control.isTestInstance,
                environment: environment
            )
            do {
                let value = try tool.run(Args(arguments), context)
                let durationMS = Self.elapsedMilliseconds(since: started)
                // Während der Abfrage ausgeschaltet, pausiert, widerrufen oder irgendein genutzter Bereich entzogen:
                // keine Daten mehr hinausgeben (gilt auch für bereichsübergreifende Werkzeuge wie `atlas_heute`).
                if case .denied(let reason) = evaluateAccess(for: tool, client: clientRecord, requiredDomains: grantedDomains) {
                    return denied(id: id, tool, arguments, client: activeClient, reason: reason, durationMS: durationMS)
                }
                // Keine Daten ohne Protokolleintrag.
                guard log(tool, arguments, .ok, client: activeClient, durationMS: durationMS) else {
                    return result(id: id, ["content": [["type": "text", "text": "Das Zugriffsprotokoll lässt sich nicht schreiben, deshalb keine Antwort."]], "isError": true])
                }
                if let activeClient { control.touchClient(activeClient.id) }
                var payload: [String: Any] = [
                    "content": [["type": "text", "text": JSONText.string(value)]],
                ]
                if let structured = value as? [String: Any], JSONSerialization.isValidJSONObject(structured) {
                    payload["structuredContent"] = structured
                }
                return result(id: id, payload)
            } catch {
                let durationMS = Self.elapsedMilliseconds(since: started)
                log(tool, arguments, .fehler, client: activeClient, durationMS: durationMS, errorDetail: error.localizedDescription)
                return result(id: id, ["content": [["type": "text", "text": error.localizedDescription]], "isError": true])
            }
        default:
            return error(id: id, code: -32601, message: "Methode nicht unterstützt: \(method)")
        }
    }

    private enum AccessEvaluation {
        case allowed(client: MCPClientRecord?, domains: Set<Speicher>)
        case denied(String)
    }

    /// Prüft globalen Schalter, frischen Client-Status und Bereichsrechte (inkl. Entzug mitten in bereichsübergreifenden Abfragen).
    private func evaluateAccess(for tool: Tool, client: MCPClientRecord?, requiredDomains: Set<Speicher>?) -> AccessEvaluation {
        guard control.isEnabled else {
            return .denied("Der Zugriff auf Atlas ist in der Mac-App ausgeschaltet (Einstellungen → KI-Zugriff).")
        }
        guard let client else { return .allowed(client: nil, domains: Set(Speicher.allCases)) }
        guard let fresh = control.client(id: client.id) else {
            return .denied("Dieser Client-Zugang wurde in Atlas widerrufen.")
        }
        guard fresh.isEnabled else {
            return .denied("Der Zugang „\(fresh.name)“ ist in Atlas pausiert.")
        }
        if let domain = tool.domain, !fresh.allowedDomains.contains(domain) {
            return .denied("Der Bereich „\(domain.displayName)“ ist für „\(fresh.name)“ nicht freigegeben.")
        }
        if let requiredDomains, !requiredDomains.isSubset(of: fresh.allowedDomains) {
            return .denied("Eine Bereichsfreigabe für „\(fresh.name)“ wurde während der Abfrage entzogen.")
        }
        return .allowed(client: fresh, domains: fresh.allowedDomains)
    }

    private static func clientAgent(from params: [String: Any]) -> String? {
        guard let info = params["clientInfo"] as? [String: Any],
              let name = info["name"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        if let version = info["version"] as? String, !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "\(name) \(version)"
        }
        return name
    }

    private static func elapsedMilliseconds(since start: ContinuousClock.Instant) -> Int {
        let duration = start.duration(to: .now)
        let ms = Double(duration.components.seconds) * 1000.0 + Double(duration.components.attoseconds) / 1_000_000_000_000_000.0
        return max(0, Int(ms.rounded()))
    }

    /// Nur Parameter, die das Werkzeug kennt, gekürzt; nie die Antwort.
    @discardableResult
    private func log(_ tool: Tool, _ arguments: [String: Any], _ outcome: MCPAccessEntry.Outcome,
                     client: MCPClientRecord?, durationMS: Int? = nil, errorDetail: String? = nil) -> Bool {
        let known = arguments.keys.sorted().filter { tool.properties[$0] != nil }.map { "\($0)=\(arguments[$0] ?? "")" }
        let text = String(known.joined(separator: ", ").prefix(120))
        let detail = errorDetail.map { String($0.prefix(160)) }
        return control.record(MCPAccessEntry(
            time: .now,
            tool: tool.name,
            arguments: text.isEmpty ? nil : text,
            outcome: outcome,
            clientID: client?.id,
            clientName: client?.name,
            durationMS: durationMS,
            errorDetail: detail
        ))
    }

    private func denied(id: Any, _ tool: Tool, _ arguments: [String: Any],
                        client: MCPClientRecord?, reason: String, durationMS: Int? = nil) -> [String: Any] {
        log(tool, arguments, .gesperrt, client: client, durationMS: durationMS, errorDetail: reason)
        return result(id: id, ["content": [["type": "text", "text": reason]], "isError": true])
    }

    private func result(id: Any, _ value: [String: Any]) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "result": value]
    }

    private func error(id: Any, code: Int, message: String) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]]
    }
}

enum JSONText {
    static func string(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return "\(value)" }
        return String(decoding: data, as: UTF8.self)
    }
}
