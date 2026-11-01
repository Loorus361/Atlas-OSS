import Foundation
@testable import AtlasMCPControlLogic

/// Minimaler MCP-Server über stdio (JSON-RPC 2.0, eine Nachricht je Zeile). Nur die Teile, die Werkzeuge brauchen:
/// `initialize`, `tools/list`, `tools/call`, `ping`. Ausgaben auf stdout sind ausschließlich Protokollnachrichten,
/// Hinweise gehen nach stderr.
struct MCPServer {
    let name: String
    let version: String
    let instructions: String
    let tools: [Tool]
    let control: MCPControl

    func run() {
        while let line = readLine(strippingNewline: true) {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if let reply = handle(line) { send(reply) }
        }
    }

    /// Unterstützte MCP-Versionen, neueste zuerst; der Client erhält eine davon (Versionsaushandlung).
    static let protocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

    /// Antwort auf eine Zeile oder `nil` bei Benachrichtigungen.
    func handle(_ line: String) -> [String: Any]? {
        guard let data = line.data(using: .utf8), let parsed = try? JSONSerialization.jsonObject(with: data) else {
            return error(id: NSNull(), code: -32700, message: "Ungültiges JSON")
        }
        guard let message = parsed as? [String: Any] else {
            return error(id: NSNull(), code: -32600, message: "Ungültige Anfrage")
        }
        // Nur echte Benachrichtigungen (gültige Methode, keine ID) bleiben ohne Antwort.
        guard let rawID = message["id"] else {
            return message["method"] is String ? nil : error(id: NSNull(), code: -32600, message: "Ungültige Anfrage")
        }
        let validID = rawID is String || (rawID as? NSNumber).map { CFGetTypeID($0) != CFBooleanGetTypeID() } == true
        let id: Any = validID ? rawID : NSNull()
        guard validID, message["jsonrpc"] as? String == "2.0", let method = message["method"] as? String else {
            return error(id: id, code: -32600, message: "Ungültige Anfrage")
        }
        let params: [String: Any]
        switch message["params"] {
        case nil, is NSNull: params = [:]
        case let value as [String: Any]: params = value
        default: return error(id: id, code: -32602, message: "„params“ muss ein Objekt sein")
        }
        switch method {
        case "initialize":
            let requested = params["protocolVersion"] as? String
            let version = requested.flatMap { Self.protocolVersions.contains($0) ? $0 : nil } ?? Self.protocolVersions[0]
            return result(id: id, [
                "protocolVersion": version,
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": name, "version": self.version],
                "instructions": instructions,
            ])
        case "ping":
            return result(id: id, [:])
        case "tools/list":
            return result(id: id, ["tools": tools.map(\.listing)])
        case "tools/call":
            guard let toolName = params["name"] as? String, let tool = tools.first(where: { $0.name == toolName }) else {
                return error(id: id, code: -32602, message: "Unbekanntes Werkzeug")
            }
            let arguments: [String: Any]
            switch params["arguments"] {
            case nil, is NSNull: arguments = [:]
            case let value as [String: Any]: arguments = value
            default: return error(id: id, code: -32602, message: "„arguments“ muss ein Objekt sein")
            }
            // Der Schalter in der Mac-App gilt je Aufruf, also auch für bereits laufende Sitzungen.
            guard control.isEnabled else {
                return denied(id: id, tool, arguments)
            }
            // Unbekannte Parameter abweisen statt still den Standardzeitraum abzufragen.
            if let unknown = arguments.keys.sorted().first(where: { tool.properties[$0] == nil }) {
                log(tool, arguments, .fehler)
                return result(id: id, ["content": [["type": "text", "text": "Unbekannter Parameter „\(unknown)“."]], "isError": true])
            }
            do {
                let value = try tool.run(Args(arguments))
                // Während der Abfrage ausgeschaltet: Die Daten gehen nicht mehr hinaus.
                guard control.isEnabled else { return denied(id: id, tool, arguments) }
                // Keine Daten ohne Protokolleintrag.
                guard log(tool, arguments, .ok) else {
                    return result(id: id, ["content": [["type": "text", "text": "Das Zugriffsprotokoll lässt sich nicht schreiben, deshalb keine Antwort."]], "isError": true])
                }
                return result(id: id, ["content": [["type": "text", "text": JSONText.string(value)]]])
            } catch {
                log(tool, arguments, .fehler)
                return result(id: id, ["content": [["type": "text", "text": error.localizedDescription]], "isError": true])
            }
        default:
            return error(id: id, code: -32601, message: "Methode nicht unterstützt: \(method)")
        }
    }

    /// Nur Parameter, die das Werkzeug kennt, gekürzt; nie die Antwort.
    @discardableResult
    private func log(_ tool: Tool, _ arguments: [String: Any], _ outcome: MCPAccessEntry.Outcome) -> Bool {
        let known = arguments.keys.sorted().filter { tool.properties[$0] != nil }.map { "\($0)=\(arguments[$0] ?? "")" }
        let text = String(known.joined(separator: ", ").prefix(120))
        return control.record(MCPAccessEntry(time: .now, tool: tool.name, arguments: text.isEmpty ? nil : text,
                                             outcome: outcome))
    }

    private func denied(id: Any, _ tool: Tool, _ arguments: [String: Any]) -> [String: Any] {
        log(tool, arguments, .gesperrt)
        return result(id: id, ["content": [["type": "text", "text": "Der Zugriff auf Atlas ist in der Mac-App ausgeschaltet (Einstellungen → KI-Zugriff)."]], "isError": true])
    }

    private func result(id: Any, _ value: [String: Any]) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "result": value]
    }

    private func error(id: Any, code: Int, message: String) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]]
    }

    private func send(_ message: [String: Any]) {
        FileHandle.standardOutput.write(Data((JSONText.string(message) + "\n").utf8))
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
