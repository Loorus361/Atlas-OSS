import Foundation
import Network

/// Lauscht lokal auf 127.0.0.1 und ::1, ist also von anderen Geräten nicht erreichbar. Verbindungen laufen auf einer
/// eigenen seriellen Warteschlange, Abfragen daneben: Eine lange Abfrage bremst weder Oberfläche noch andere Anfragen
/// noch das Ausschalten.
final class MCPListener: @unchecked Sendable {
    enum State: Equatable, Sendable {
        case running(ipv6: Bool)
        case failed(String)
    }

    private struct TrackedConnection {
        let connection: NWConnection
        let timeout: DispatchWorkItem
    }

    private static let maxConnections = 16
    private static let timeout: DispatchTimeInterval = .seconds(30)

    private let queue = DispatchQueue(label: "org.example.Atlas.mcp")
    private let gate: MCPHTTPGate
    private var ipv4Listener: NWListener?
    private var ipv6Listener: NWListener?
    private var onState: (@Sendable (State) -> Void)?
    private var ipv4Ready = false
    private var connections: [ObjectIdentifier: TrackedConnection] = [:]

    init(gate: MCPHTTPGate) { self.gate = gate }

    func start(onState: @escaping @Sendable (State) -> Void) {
        queue.async { [self] in
            self.onState = onState
            self.ipv4Ready = false
            guard let port = NWEndpoint.Port(rawValue: gate.port) else { return onState(.failed("Ungültiger Port")) }
            do {
                let v4 = try makeListener(host: .ipv4(.loopback), port: port)
                v4.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.ipv4Ready = true
                        self.onState?(.running(ipv6: false))
                        self.startIPv6(port: port)
                    case .failed(let error), .waiting(let error):
                        let report = self.onState
                        self.stopNow()
                        report?(.failed(Self.message(for: error)))
                    default: break
                    }
                }
                self.ipv4Listener = v4
                v4.start(queue: queue)
            } catch {
                onState(.failed(error.localizedDescription))
            }
        }
    }

    /// Ergänzt IPv6-Loopback (`::1`), damit `http://localhost:<port>/mcp` auf macOS ohne Verbindungsfehler klappt.
    /// Meldet den IPv6-Status transparent an die Oberfläche; scheitert IPv6, bleibt IPv4 aktiv.
    private func startIPv6(port: NWEndpoint.Port) {
        guard ipv6Listener == nil else { return }
        guard let v6 = try? makeListener(host: .ipv6(.loopback), port: port) else { return }
        v6.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                if self.ipv4Ready { self.onState?(.running(ipv6: true)) }
            case .failed, .waiting:
                self.ipv6Listener?.stateUpdateHandler = nil
                self.ipv6Listener?.cancel()
                self.ipv6Listener = nil
                if self.ipv4Ready { self.onState?(.running(ipv6: false)) }
            default: break
            }
        }
        ipv6Listener = v6
        v6.start(queue: queue)
    }

    private func makeListener(host: NWEndpoint.Host, port: NWEndpoint.Port) throws -> NWListener {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: host, port: port)
        parameters.allowLocalEndpointReuse = true
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        return listener
    }

    func stop() {
        queue.async { [self] in stopNow() }
    }

    private func stopNow() {
        onState = nil
        ipv4Ready = false
        for listener in [ipv4Listener, ipv6Listener] {
            listener?.stateUpdateHandler = nil
            listener?.cancel()
        }
        ipv4Listener = nil
        ipv6Listener = nil
        for tracked in connections.values {
            tracked.timeout.cancel()
            tracked.connection.cancel()
        }
        connections.removeAll()
    }

    private static func message(for error: NWError) -> String {
        if case .posix(.EADDRINUSE) = error { return "Port belegt, vielleicht läuft Atlas zweimal" }
        return error.localizedDescription
    }

    private func accept(_ connection: NWConnection) {
        guard connections.count < Self.maxConnections else {
            connection.start(queue: queue)
            let busy = MCPHTTPResponse.jsonError(status: 503, message: "Server ausgelastet, bitte kurz warten.")
            connection.send(content: busy.serialized, contentContext: .finalMessage, isComplete: true,
                            completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        let id = ObjectIdentifier(connection)
        let timeoutItem = DispatchWorkItem { [weak self, weak connection] in
            connection?.cancel()
            self?.connections[id] = nil
        }
        connections[id] = TrackedConnection(connection: connection, timeout: timeoutItem)
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.cleanup(id)
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + Self.timeout, execute: timeoutItem)
        receive(on: connection, buffer: Data())
    }

    private func cleanup(_ id: ObjectIdentifier) {
        if let tracked = connections.removeValue(forKey: id) {
            tracked.timeout.cancel()
        }
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            let incoming = data ?? Data()
            if buffer.count + incoming.count > MCPHTTPParser.maxRawRequestBytes {
                self.finish(connection, with: .jsonError(status: 413, message: "Anfrage zu groß."))
                return
            }
            let buffer = buffer + incoming
            switch MCPHTTPParser.parse(buffer) {
            case .complete(let request):
                let gate = self.gate
                DispatchQueue.global(qos: .userInitiated).async {
                    self.finish(connection, with: gate.respond(to: request))
                }
            case .rejected(let status):
                self.finish(connection, with: .jsonError(status: status, message: "Ungültige HTTP-Anfrage."))
            case .incomplete:
                if isComplete || error != nil {
                    connection.cancel()
                } else {
                    self.receive(on: connection, buffer: buffer)
                }
            }
        }
    }

    private func finish(_ connection: NWConnection, with response: MCPHTTPResponse) {
        let id = ObjectIdentifier(connection)
        connection.send(content: response.serialized, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { [weak self] _ in
            if let listener = self {
                listener.queue.async { listener.cleanup(id) }
            }
            connection.cancel()
        })
    }
}
