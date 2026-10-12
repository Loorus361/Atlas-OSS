import Foundation

/// Minimaler MCP-Server über stdio (JSON-RPC 2.0, eine Nachricht je Zeile). Nur die Teile, die Werkzeuge brauchen:
/// `initialize`, `tools/list`, `tools/call`, `ping`. Ausgaben auf stdout sind ausschließlich Protokollnachrichten,
/// Hinweise gehen nach stderr.
struct MCPServer {
    let name: String
    let version: String
    let instructions: String
    let tools: [Tool]

    func run() {
        while let line = readLine(strippingNewline: true) {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if let reply = handle(line) { send(reply) }
        }
    }

    /// Antwort auf eine Zeile oder `nil` bei Benachrichtigungen.
    func handle(_ line: String) -> [String: Any]? {
        guard let data = line.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return error(id: NSNull(), code: -32700, message: "Ungültiges JSON")
        }
        guard let id = message["id"], let method = message["method"] as? String else { return nil }
        let params = message["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            let requested = params["protocolVersion"] as? String ?? "2025-06-18"
            return result(id: id, [
                "protocolVersion": requested,
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": name, "version": version],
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
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            do {
                let value = try tool.run(Args(arguments))
                return result(id: id, ["content": [["type": "text", "text": JSONText.string(value)]]])
            } catch {
                return result(id: id, ["content": [["type": "text", "text": error.localizedDescription]], "isError": true])
            }
        default:
            return error(id: id, code: -32601, message: "Methode nicht unterstützt: \(method)")
        }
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
