import Foundation
import Network

/// Lauscht nur auf 127.0.0.1, ist also von anderen Geräten nicht erreichbar. Verbindungen laufen auf einer eigenen seriellen
/// Warteschlange, Abfragen daneben: Eine lange Abfrage bremst weder Oberfläche noch andere Anfragen noch das Ausschalten.
final class MCPListener: @unchecked Sendable {
    enum State: Sendable {
        case running
        case failed(String)
    }

    private static let maxConnections = 16
    private static let timeout: DispatchTimeInterval = .seconds(30)

    private let queue = DispatchQueue(label: "org.example.Atlas.mcp")
    private let gate: MCPHTTPGate
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]

    init(gate: MCPHTTPGate) { self.gate = gate }

    func start(onState: @escaping @Sendable (State) -> Void) {
        queue.async { [self] in
            guard let port = NWEndpoint.Port(rawValue: gate.port) else { return onState(.failed("Ungültiger Port")) }
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
            parameters.allowLocalEndpointReuse = true
            do {
                let listener = try NWListener(using: parameters)
                listener.newConnectionHandler = { [weak self] in self?.accept($0) }
                listener.stateUpdateHandler = { [weak self] state in
                    switch state {
                    case .ready: onState(.running)
                    case .failed(let error), .waiting(let error):
                        self?.stopNow()
                        onState(.failed(Self.message(for: error)))
                    default: break
                    }
                }
                self.listener = listener
                listener.start(queue: queue)
            } catch {
                onState(.failed(error.localizedDescription))
            }
        }
    }

    func stop() {
        queue.async { [self] in stopNow() }
    }

    private func stopNow() {
        listener?.stateUpdateHandler = nil
        listener?.cancel()
        listener = nil
        connections.values.forEach { $0.cancel() }
        connections.removeAll()
    }

    private static func message(for error: NWError) -> String {
        if case .posix(.EADDRINUSE) = error { return "Port belegt, vielleicht läuft Atlas zweimal" }
        return error.localizedDescription
    }

    private func accept(_ connection: NWConnection) {
        guard connections.count < Self.maxConnections else { return connection.cancel() }
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.connections[id] = nil
            default: break
            }
        }
        connection.start(queue: queue)
        // Hängende Verbindungen sollen keinen der wenigen Plätze dauerhaft belegen.
        queue.asyncAfter(deadline: .now() + Self.timeout) { connection.cancel() }
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            let buffer = buffer + (data ?? Data())
            switch MCPHTTPParser.parse(buffer) {
            case .complete(let request):
                let gate = self.gate
                DispatchQueue.global(qos: .userInitiated).async {
                    self.finish(connection, with: gate.respond(to: request))
                }
            case .rejected(let status):
                self.finish(connection, with: MCPHTTPResponse(status: status))
            case .incomplete:
                if isComplete || error != nil { connection.cancel() } else { self.receive(on: connection, buffer: buffer) }
            }
        }
    }

    private func finish(_ connection: NWConnection, with response: MCPHTTPResponse) {
        connection.send(content: response.serialized, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { _ in connection.cancel() })
    }
}
