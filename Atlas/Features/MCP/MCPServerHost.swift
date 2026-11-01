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
    /// Der Wunsch gilt auch, wenn sich der Schalter nicht speichern ließ: Nach einem Ausschalten startet nichts von selbst.
    private var wantsRunning = false
    private var retryTask: Task<Void, Never>?

    var isOn: Bool { status == .starting || status == .running }
    var address: String { "http://127.0.0.1:\(control.port)/mcp" }

    /// Prüfinstanzen starten nur auf Wunsch: Sie dürfen nie unbemerkt Daten anbieten.
    func startAtLaunch() {
        if !control.isTestInstance, control.isEnabled {
            wantsRunning = true
            start()
        }
    }

    func setEnabled(_ enabled: Bool) {
        // Ausschalten wirkt auch dann, wenn sich der Schalter nicht speichern lässt.
        wantsRunning = false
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

    /// Fertiger Befehl zum einmaligen Einrichten in Claude Code, einschließlich Zugangsschlüssel. Ersetzt eine frühere
    /// Anmeldung gleichen Namens, sonst lehnt Claude Code das Anlegen ab und nutzt weiter die alte.
    func claudeCommand() throws -> String {
        let token = try control.accessToken()
        return "claude mcp remove atlas --scope user >/dev/null 2>&1; claude mcp add --scope user --transport http atlas \(address) --header \"Authorization: Bearer \(token)\""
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
        retryTask?.cancel()
        retryTask = nil
        listener?.stop()
        listener = nil
        status = .off
    }
}
