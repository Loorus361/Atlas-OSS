import Foundation
import Observation

/// Der MCP-Server läuft in der Mac-App, solange sie geöffnet und der Zugriff eingeschaltet ist (docs/ENTWICKLUNG.md).
@MainActor @Observable
final class MCPServerHost {
    enum Status: Equatable {
        case off, starting, running
        case failed(String)
    }

    static let shared = MCPServerHost()

    let control = MCPControl.standard()
    private(set) var status = Status.off
    private var listener: MCPListener?

    var isOn: Bool { status != .off }
    var address: String { "http://127.0.0.1:\(control.port)/mcp" }

    /// Prüfinstanzen starten nur auf Wunsch: Sie dürfen nie unbemerkt Daten anbieten.
    func startAtLaunch() {
        if !control.isTestInstance, control.isEnabled { start() }
    }

    func setEnabled(_ enabled: Bool) {
        do {
            try control.setEnabled(enabled)
            if enabled { start() } else { stop() }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Fertiger Befehl zum einmaligen Einrichten in Claude Code, einschließlich Zugangsschlüssel.
    func claudeCommand() throws -> String {
        let token = try control.accessToken()
        return "claude mcp add --scope user --transport http atlas \(address) --header \"Authorization: Bearer \(token)\""
    }

    private func start() {
        stop()
        do {
            let gate = MCPHTTPGate(token: try control.accessToken(), port: control.port, server: AtlasTools.server(control: control))
            let listener = MCPListener(gate: gate)
            self.listener = listener
            status = .starting
            listener.start { [weak self, weak listener] state in
                Task { @MainActor in
                    // Meldungen eines inzwischen beendeten Listeners zählen nicht mehr.
                    guard let self, let listener, self.listener === listener else { return }
                    switch state {
                    case .running: self.status = .running
                    case .failed(let message):
                        self.listener = nil
                        self.status = .failed(message)
                    }
                }
            }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private func stop() {
        listener?.stop()
        listener = nil
        status = .off
    }
}
