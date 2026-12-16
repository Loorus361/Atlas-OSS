import Foundation
import Observation

enum MCPClientPreset: String, CaseIterable, Identifiable, Sendable {
    case t3Code = "T3 Code"
    case claudeCode = "Claude Code"
    case codex = "Codex"
    case genericJSON = "Allgemein (JSON)"

    var id: Self { self }

    var defaultName: String {
        switch self {
        case .t3Code: "T3 Code"
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .genericJSON: "Neuer Client"
        }
    }

    var hint: String {
        switch self {
        case .t3Code: "In T3 Code unter Einstellungen → Tools → MCP-Server als HTTP-Server eintragen (oder direkt im Chat per t3_mcp_server_update)."
        case .claudeCode: "Einmal im Terminal ausführen. Enthält den Schlüssel (nicht öffentlich teilen)."
        case .codex: "In ~/.codex/config.toml einfügen und Codex neu starten."
        case .genericJSON: "Passt für MCP-Clients mit JSON-Konfiguration (z. B. Cursor oder eigene Skripte)."
        }
    }

    func snippet(address: String, token: String) -> String {
        switch self {
        case .t3Code:
            return """
            {
              "url": "\(address)",
              "headers": {
                "Authorization": "Bearer \(token)"
              }
            }
            """
        case .claudeCode:
            return "claude mcp remove atlas --scope user >/dev/null 2>&1; claude mcp add --scope user --transport http atlas \(address) --header \"Authorization: Bearer \(token)\""
        case .codex:
            return """
            [mcp_servers.atlas]
            url = "\(address)"
            http_headers = { Authorization = "Bearer \(token)" }
            """
        case .genericJSON:
            return """
            {
              "mcpServers": {
                "atlas": {
                  "url": "\(address)",
                  "headers": {
                    "Authorization": "Bearer \(token)"
                  }
                }
              }
            }
            """
        }
    }
}

/// Der MCP-Server läuft in der Mac-App, solange sie geöffnet und der Zugriff eingeschaltet ist (docs/ENTWICKLUNG.md).
@MainActor @Observable
final class MCPServerHost {
    enum Status: Equatable {
        case off, starting
        case running(ipv6: Bool)
        case failed(String)

        var isRunning: Bool {
            if case .running = self { true } else { false }
        }
    }

    enum ConnectionTestState: Equatable {
        case idle
        case running
        case succeeded(toolCount: Int, latencyMS: Int)
        case failed(String)
    }

    static let shared = MCPServerHost()

    let control = MCPControl.standard()
    private(set) var status = Status.off
    private(set) var clients: [MCPClientRecord] = []
    private(set) var clientsGeneration = 0
    private(set) var logGeneration = 0
    private(set) var testState = ConnectionTestState.idle
    private var listener: MCPListener?
    private var selfTestToken: String?
    /// Der Wunsch gilt auch, wenn sich der Schalter nicht speichern ließ: Nach einem Ausschalten startet nichts von selbst.
    private var wantsRunning = false
    private var retryTask: Task<Void, Never>?
    private var testTask: Task<Void, Never>?

    var isOn: Bool { status == .starting || status.isRunning }
    var address: String { "http://127.0.0.1:\(control.port)/mcp" }

    /// Prüfinstanzen starten nur auf Wunsch: Sie dürfen nie unbemerkt Daten anbieten.
    func startAtLaunch() {
        refreshClients()
        if !control.isTestInstance, control.isEnabled {
            wantsRunning = true
            start()
        }
    }

    func refreshClients() {
        clientsGeneration &+= 1
        clients = control.clients()
    }

    func applyLoadedClients(_ loaded: [MCPClientRecord], generation: Int) {
        guard generation == clientsGeneration else { return }
        clients = loaded
    }

    func setEnabled(_ enabled: Bool) {
        // Ausschalten wirkt auch dann, wenn sich der Schalter nicht speichern lässt.
        wantsRunning = false
        cancelTest()
        if !enabled { stop() }
        do {
            try control.setEnabled(enabled)
            if enabled {
                wantsRunning = true
                start()
            }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    func addClient(name: String, allowedDomains: Set<Speicher>) throws -> (client: MCPClientRecord, token: String) {
        let created = try control.createClient(name: name, allowedDomains: allowedDomains)
        refreshClients()
        return created
    }

    func setClientEnabled(_ id: UUID, enabled: Bool) throws {
        try control.setClientEnabled(id, enabled: enabled)
        refreshClients()
    }

    func updateClient(_ id: UUID, name: String? = nil, allowedDomains: Set<Speicher>? = nil) throws {
        try control.updateClient(id, name: name, allowedDomains: allowedDomains)
        refreshClients()
    }

    func revokeClient(_ id: UUID) throws {
        try control.revokeClient(id)
        refreshClients()
    }

    func clearLog() throws {
        try control.clearLog()
        logGeneration &+= 1
    }

    /// Prüft lokal per echter HTTP-Anfrage (`initialize` + `tools/list`), ob der Server sauber erreichbar ist.
    func testConnection() {
        cancelTest()
        guard status.isRunning, let probeToken = selfTestToken else {
            testState = .failed("Server läuft nicht.")
            return
        }
        guard let url = URL(string: address) else {
            testState = .failed("Ungültige Adresse.")
            return
        }
        testState = .running
        let started = ContinuousClock.now
        testTask = Task {
            do {
                let initBody = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"Atlas Selbsttest","version":"1.0"}}}"#
                let initResponse = try await Self.postJSON(url: url, token: probeToken, body: initBody)
                guard !Task.isCancelled else { return }
                guard initResponse.status == 200 else {
                    testState = .failed("initialize: HTTP \(initResponse.status)")
                    return
                }
                let listBody = #"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}"#
                let listResponse = try await Self.postJSON(url: url, token: probeToken, body: listBody)
                guard !Task.isCancelled else { return }
                guard listResponse.status == 200,
                      let parsed = try? JSONSerialization.jsonObject(with: listResponse.data) as? [String: Any],
                      let result = parsed["result"] as? [String: Any],
                      let tools = result["tools"] as? [[String: Any]] else {
                    testState = .failed("tools/list: HTTP \(listResponse.status)")
                    return
                }
                let elapsed = started.duration(to: .now)
                let ms = max(1, Int((Double(elapsed.components.seconds) * 1000.0 + Double(elapsed.components.attoseconds) / 1e15).rounded()))
                testState = .succeeded(toolCount: tools.count, latencyMS: ms)
            } catch {
                guard !Task.isCancelled else { return }
                testState = .failed(error.localizedDescription)
            }
        }
    }

    private func cancelTest() {
        testTask?.cancel()
        testTask = nil
        testState = .idle
    }

    private static func postJSON(url: URL, token: String, body: String) async throws -> (status: Int, data: Data) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 5
        request.httpBody = Data(body.utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (status, data)
    }

    private func start() {
        stop()
        do {
            try control.migrateLegacyTokenIfNeeded()
            refreshClients()
            let probe = MCPControl.generateToken()
            selfTestToken = probe
            let gate = MCPHTTPGate(selfTestToken: probe, port: control.port, server: AtlasTools.server(control: control))
            let listener = MCPListener(gate: gate)
            self.listener = listener
            status = .starting
            listener.start { [weak self, weak listener] state in
                Task { @MainActor in
                    // Meldungen eines inzwischen beendeten Listeners zählen nicht mehr.
                    guard let self, let listener, self.listener === listener else { return }
                    switch state {
                    case .running(let ipv6): self.status = .running(ipv6: ipv6)
                    case .failed(let message):
                        self.listener = nil
                        self.selfTestToken = nil
                        self.status = .failed(message)
                        self.retry()
                    }
                }
            }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Z. B. wenn der Port gerade noch belegt ist. Danach kommt der Server von selbst wieder, solange niemand ausschaltet.
    private func retry() {
        retryTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled, wantsRunning { start() }
        }
    }

    private func stop() {
        cancelTest()
        retryTask?.cancel()
        retryTask = nil
        listener?.stop()
        listener = nil
        selfTestToken = nil
        status = .off
    }
}
