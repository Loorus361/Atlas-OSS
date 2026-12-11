import Foundation
import Observation

/// Aus RosieGassis Start-Erfassung übernommen, mit atomaren Atlas-Speicheroperationen als Abhängigkeiten.
/// Verwendet ausschließlich frische Proben des vorhandenen GPS-Stroms; keine weitere Standortfreigabe.
@MainActor @Observable
final class WeatherCaptureEngine {
    var consent = false { didSet { if !consent { cancel() } } }
    private(set) var message = "Wetter deaktiviert"
    private(set) var walkID: UUID?
    @ObservationIgnored var onCommit: (() -> Void)?
    private let claim: (UUID) throws -> Bool
    private let active: (UUID, Bool) -> Bool
    private let attach: (UUID, WeatherSnapshot) throws -> Void
    private let fetch: (WeatherCoordinate, WeatherLocationSource) async throws -> WeatherSnapshot
    private let now: () -> Date
    private let timeout: Duration
    private var task: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var token = UUID()
    private var beganAt: Date?
    private var recordsRoute = false
    private var samples: [WeatherLocationSample] = []

    init(timeout: Duration = .seconds(30), now: @escaping () -> Date = { Date() },
         claim: @escaping (UUID) throws -> Bool, active: @escaping (UUID, Bool) -> Bool,
         attach: @escaping (UUID, WeatherSnapshot) throws -> Void,
         fetch: @escaping (WeatherCoordinate, WeatherLocationSource) async throws -> WeatherSnapshot) {
        self.timeout = timeout; self.now = now; self.claim = claim
        self.active = active; self.attach = attach; self.fetch = fetch
    }

    func capture(_ id: UUID, recordRoute: Bool, home: WeatherCoordinate?) {
        guard walkID != id else { return }
        do { guard try claim(id) else { return } }
        catch { message = "Wetter nicht gespeichert · Runde läuft weiter"; return }
        cancel()
        walkID = id
        guard consent else { message = "Wetter deaktiviert · keine Koordinaten übertragen"; return }
        let request = token
        beganAt = now()
        recordsRoute = recordRoute
        message = "Wetter wird beim Start geladen …"
        deadline = Task { [weak self, timeout] in
            do { try await Task.sleep(for: timeout) } catch { return }
            guard let self, self.token == request else { return }
            self.cancel()
            self.message = "Wetter nicht verfügbar · Zeitlimit · Runde läuft weiter"
        }
        task = Task { [weak self] in
            guard let self else { return }
            defer { if self.token == request { self.deadline?.cancel(); self.deadline = nil } }
            while self.consent, self.token == request, !Task.isCancelled, self.active(id, recordRoute), self.withinBudget {
                let evidence = WeatherLocalityPolicy.uniqueObservations(self.samples)
                let gps = evidence.last { (0...100).contains($0.accuracy) }?.coordinate
                if let choice = WeatherLocationResolver.resolve(recordRoute: recordRoute, gps: gps,
                                                                 home: home, localitySamples: evidence) {
                    do {
                        let snapshot = try await self.fetch(choice.coordinate, choice.source)
                        guard self.consent, self.token == request, !Task.isCancelled,
                              self.active(id, recordRoute), self.withinBudget else { return }
                        try snapshot.validate()
                        try self.attach(id, snapshot)
                        self.onCommit?()
                        self.message = "Wetter beim Start · Open-Meteo"
                    } catch {
                        guard self.token == request, !Task.isCancelled else { return }
                        self.message = "Wetter nicht erreichbar · Runde läuft weiter"
                    }
                    return
                }
                if !recordRoute {
                    self.message = "Wetter nicht verfügbar · Zuhause nicht festgelegt"
                    return
                }
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
        }
    }

    func noteLocalitySample(_ id: UUID, _ sample: WeatherLocationSample) {
        guard consent, walkID == id, let beganAt, samples.count < 32,
              WeatherLocalityPolicy.accepts(sample, capturedFrom: beganAt, receivedAt: now()) else { return }
        samples.append(sample)
    }
    func invalidateUnlessActive(_ id: UUID?) {
        guard let walkID else { return }
        if id != walkID || !active(walkID, recordsRoute) { cancel() }
    }
    private var withinBudget: Bool {
        guard let beganAt else { return false }
        let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
        return (0...seconds).contains(now().timeIntervalSince(beganAt))
    }
    func cancel() {
        token = UUID(); task?.cancel(); deadline?.cancel(); deadline = nil
        samples = []; beganAt = nil
        message = "Kein Wetter · Anfrage beendet"
    }
    func wait() async { await task?.value }
}
