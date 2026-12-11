import Foundation
import Network
import Observation

/// Weiterer Datenbereich (z. B. Rosie), der Anstöße und Statusanzeige des Abgleichs mitbenutzt.
@MainActor protocol SyncParticipant: AnyObject {
    /// Kurzer, dauerhafter Name für Merkzeichen (z. B. „privat“).
    var name: String { get }
    func sync(using backend: any SyncBackend) async throws
    func pendingCount() throws -> Int
    /// Vollständiger Altbestand, einschließlich Löschvermerken, vor dem ersten iCloud-Abgleich.
    func legacyCloudRows() throws -> [CloudLegacyRecord]
    /// Nach erfolgreichem Import lokale Versand- und Lesestände auf die neue Gegenstelle ausrichten.
    func prepareForCloud(versions: [String: [String: Int]]) throws
}

/// Ablauf des Abgleichs: erst ausstehende Änderungen hochladen, dann alles seit dem letzten Stand lesen.
/// Anstöße: App aktiv, Netzwechsel, lokale Änderung, stilles iCloud-Signal, manueller Abgleich, etwa jede Minute.
@MainActor @Observable
final class SyncEngine {
    private(set) var snapshot = SyncSnapshot()
    let notices = SyncNotices()
    private(set) var isSyncing = false
    private(set) var lastError: String?
    private(set) var lastAttempt: Date?

    private let expected: Set<String>
    private let setupError: String?
    private let cloud: CloudBackend?
    private var participants: [any SyncParticipant] = []
    private var rerun = false
    private var failingSince: Date?
    private var active = false
    private var loopTask: Task<Void, Never>?
    private var debounce: Task<Void, Never>?
    private let pathMonitor = NWPathMonitor()

    static let interval: Duration = .seconds(60)

    /// Nur der von MacBeta selbst gesetzte Pfad gehört zum regulären Beta-Betrieb.
    static func staysOffline(_ env: [String: String], betaStore: String? = nil, isBeta: Bool = false) -> Bool {
        if env["ATLAS_NOTES_OFFLINE"] == "1" { return true }
        return env.contains { key, value in
            guard key.hasPrefix("ATLAS_"), key.hasSuffix("_STORE"), !value.isEmpty else { return false }
            if key == "ATLAS_TEST_STORE", isBeta {
                if value == betaStore { return false }
                if env["ATLAS_BETA_CLOUD_TEST"] == "1", let zone = env["ATLAS_BETA_CLOUD_ZONE"],
                   !zone.isEmpty, zone != "Atlas" { return false }
            }
            return true
        }
    }

    static func makeDefault(betaStore: String? = nil) -> SyncEngine {
        let isBeta = Bundle.main.object(forInfoDictionaryKey: "AtlasIsBeta") as? String == "YES"
        guard !staysOffline(ProcessInfo.processInfo.environment, betaStore: betaStore, isBeta: isBeta) else {
            return SyncEngine(cloud: nil)
        }
        do {
            let engine = SyncEngine(cloud: try CloudBackend.makeDefault())
            engine.observeNetwork()
            return engine
        } catch {
            return SyncEngine(cloud: nil, setupError: "iCloud-Abgleich nicht verfügbar. \(error.localizedDescription)")
        }
    }

    init(cloud: CloudBackend?, expected: Set<String> = ["rosie", "gassi", "pflege", "privat", "gesundheit"],
         setupError: String? = nil) {
        self.cloud = cloud
        self.expected = expected
        self.setupError = setupError
        if let setupError { fail(setupError) }
        else if cloud == nil { snapshot.connection = .offline }
    }

    private func observeNetwork() {
        CloudSignal.onChange = { [weak self] in await self?.syncNow() }
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in if self?.active == true { await self?.syncNow() } }
        }
        pathMonitor.start(queue: .global(qos: .utility))
    }

    /// Nimmt einen weiteren Bereich in den Abgleich auf (einmal beim Start).
    func add(_ participant: any SyncParticipant) {
        participants.append(participant)
    }

    // MARK: Anstöße

    func becameActive() {
        // Auch ein schon laufender Hintergrundabgleich ersetzt die neue Prüfung nicht.
        if !active, snapshot.connection == .reachable { snapshot.connection = .starting }
        if isSyncing { rerun = true } else { Task { await syncNow() } }
        guard !active else { return }
        active = true
        loopTask?.cancel()
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: Self.interval) } catch { return }
                guard !Task.isCancelled else { return }
                await self?.syncNow()
            }
        }
    }

    func becameInactive() {
        active = false
        if snapshot.connection == .reachable { snapshot.connection = .starting }
        loopTask?.cancel(); loopTask = nil
    }

    /// Nach lokaler Änderung kurz warten, damit nicht jeder Tastendruck einzeln hochgeladen wird.
    func localChange() {
        refreshCounts()
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    func syncNow() async {
        if isSyncing { rerun = true; return }
        isSyncing = true
        defer { isSyncing = false }
        repeat {
            rerun = false
            await runOnce()
        } while rerun
    }

    // MARK: Ablauf

    private func runOnce() async {
        lastAttempt = .now
        guard let cloud else {
            if let setupError { fail(setupError) }
            else { snapshot.connection = .offline }
            refreshCounts()
            return
        }
        do {
            try await cloud.refresh()
            var rejected: [String] = []
            for participant in participants {
                do {
                    if try !cloud.isPrepared(participant.name) {
                        let rows = try participant.legacyCloudRows()
                        try await cloud.replica.importLegacy(rows)
                        try participant.prepareForCloud(versions: cloud.replica.legacyVersions(rows))
                        try cloud.markPrepared(participant.name)
                    }
                    try await participant.sync(using: cloud)
                } catch let error as CloudPushError where error.code == "22023" {
                    // Nur ungültige Einträge isolieren. Konto-, Netz- und Revisionsfehler betreffen alle.
                    rejected.append("\(participant.name.capitalized) · \(error.localizedDescription)")
                }
            }
            guard refreshCounts() else { return }
            if !rejected.isEmpty { return fail(rejected.joined(separator: "\n")) }
            guard !rerun else { return }
            failingSince = nil
            lastError = nil
            snapshot.lastSuccess = .now
            snapshot.connection = .reachable
        } catch {
            // Der Grund für eine unbekannte Anzahl bleibt auch bei gleichzeitigem Netzfehler sichtbar.
            let countError = refreshCounts() ? nil : lastError
            lastError = [error.localizedDescription, countError].compactMap { $0 }.joined(separator: "\n")
            switch error {
            case CloudAccountError.signedOut: snapshot.connection = .signedOut
            case CloudAccountError.otherAccount: snapshot.connection = .otherAccount
            case CloudAccountError.quotaExceeded: snapshot.connection = .quotaExceeded
            case let url as URLError where [.notConnectedToInternet, .networkConnectionLost, .timedOut,
                .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed,
                .internationalRoamingOff].contains(url.code):
                snapshot.connection = .offline
            default: fail(lastError ?? error.localizedDescription)
            }
        }
    }

    private func fail(_ message: String) {
        lastError = message
        let since = failingSince ?? Date()
        failingSince = since
        snapshot.connection = .failing(since: since)
    }

    /// Ein unbekannter Zähler darf weder als null noch als letzter erfolgreicher Stand erscheinen.
    @discardableResult
    func refreshCounts() -> Bool {
        func unreadable(_ reason: String) -> Bool {
            snapshot.pending = nil
            fail([setupError, reason].compactMap { $0 }.joined(separator: "\n"))
            return false
        }
        let missing = expected.subtracting(participants.map(\.name))
        guard missing.isEmpty else {
            return unreadable("Speicher nicht verfügbar: \(missing.sorted().joined(separator: ", ")).")
        }
        var pending = 0
        for participant in participants {
            do { pending += try participant.pendingCount() }
            catch {
                return unreadable("\(participant.name.capitalized) · Ausstehende Änderungen nicht lesbar. \(error.localizedDescription)")
            }
        }
        snapshot.pending = pending
        return true
    }
}
