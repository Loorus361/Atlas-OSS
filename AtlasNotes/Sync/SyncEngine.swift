import Foundation
import Network
import Observation

/// Weiterer Datenbereich (z. B. Rosie), der Anstöße und Statusanzeige des Abgleichs mitbenutzt.
@MainActor protocol SyncParticipant: AnyObject {
    /// Kurzer, dauerhafter Name für Merkzeichen (z. B. „privat“).
    var name: String { get }
    func sync(using backend: any SyncBackend) async throws
    func pendingCount() -> Int
    /// Vollständiger Altbestand, einschließlich Löschvermerken, vor dem ersten iCloud-Abgleich.
    func legacyCloudRows() throws -> [CloudLegacyRecord]
    /// Nach erfolgreichem Import lokale Versand- und Lesestände auf die neue Gegenstelle ausrichten.
    func prepareForCloud(versions: [String: [String: Int]]) throws
}

/// Ablauf des Abgleichs: erst ausstehende Änderungen hochladen, dann alles seit dem letzten Stand lesen.
/// Anstöße: App aktiv, Netzwechsel, lokale Änderung, stilles iCloud-Signal, Ziehen zum Aktualisieren, etwa jede Minute.
@MainActor @Observable
final class SyncEngine {
    private(set) var snapshot = SyncSnapshot(connection: .starting, lastSuccess: nil, pending: 0, conflicts: 0)
    let notices = SyncNotices()
    private(set) var isSyncing = false
    private(set) var lastError: String?
    private(set) var lastAttempt: Date?

    private let store: NotesStore
    private let cloud: CloudBackend?
    private var participants: [any SyncParticipant] = []
    private var rerun = false
    private var failingSince: Date?
    private var active = false
    private var loopTask: Task<Void, Never>?
    private var debounce: Task<Void, Never>?
    private let pathMonitor = NWPathMonitor()

    static let interval: Duration = .seconds(60)
    /// Prüfhilfe: `ATLAS_NOTES_OFFLINE=1` verhält sich wie fehlendes Netz (Offline- und Konflikttests).
    private let simulateOffline = ProcessInfo.processInfo.environment["ATLAS_NOTES_OFFLINE"] == "1"

    init(store: NotesStore) {
        self.store = store
        do { cloud = try CloudBackend.makeDefault() } catch {
            cloud = nil
            lastError = "iCloud-Abgleich nicht verfügbar: \(error.localizedDescription)"
            failingSince = .now
        }
        refreshCounts()
        if cloud != nil { CloudSignal.onChange = { [weak self] in await self?.syncNow() } }
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in if self?.active == true { await self?.syncNow() } }
        }
        pathMonitor.start(queue: .global(qos: .utility))
    }

    /// Nimmt einen weiteren Bereich in den Abgleich auf (einmal beim Start).
    func add(_ participant: any SyncParticipant) {
        participants.append(participant)
        refreshCounts()
    }

    // MARK: Anstöße

    func becameActive() {
        Task { await syncNow() }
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
        guard let cloud else { return setConnection(.failing(since: failingSince ?? .now)) }
        if simulateOffline { return handle(URLError(.notConnectedToInternet)) }
        let backend: any SyncBackend = cloud
        do {
            try await prepareCloud(cloud)
            // Eine abgewiesene Notiz darf den Abgleich der übrigen nicht blockieren.
            var rejected: Error?
            for note in try store.uploadQueue() {
                let sent = NoteMerge.Sent(content: note.content, baseVersion: note.serverVersion)
                do {
                    let result = try await backend.pushNote(note)
                    try store.applyPush(note.id, sent: sent, result: result)
                    if result == .missing { rerun = true }
                } catch let error as CloudPushError {
                    rejected = error
                }
            }
            while true {
                let cursor = try store.cursor()
                let rows = try await backend.noteChanges(after: cursor)
                try store.applyServer(rows)
                if rows.count < NotesCloud.pageSize { break }
            }
            for participant in participants { try await participant.sync(using: backend) }
            try await expireTrash(cloud)
            if let rejected { throw rejected }
            failingSince = nil
            lastError = nil
            snapshot.lastSuccess = .now
            setConnection(.reachable)
        } catch {
            handle(error)
        }
    }

    /// iCloud-Stand holen; beim ersten Abgleich über iCloud den lokalen Bestand je Bereich zum Hochladen vormerken.
    private func prepareCloud(_ cloud: CloudBackend) async throws {
        try await cloud.refresh()
        if !cloud.isPrepared("notizen") {
            let rows = try store.legacyCloudRows()
            try await cloud.replica.importLegacy(rows)
            try store.prepareForCloud(versions: cloud.replica.legacyVersions(rows)["notes"] ?? [:])
            try cloud.markPrepared("notizen")
        }
        for participant in participants where !cloud.isPrepared(participant.name) {
            let rows = try participant.legacyCloudRows()
            try await cloud.replica.importLegacy(rows)
            try participant.prepareForCloud(versions: cloud.replica.legacyVersions(rows))
            try cloud.markPrepared(participant.name)
        }
        refreshCounts()
    }

    /// Tägliche Papierkorb-Leerung (früher auf dem Server): einmal am Tag auf irgendeinem Gerät.
    private func expireTrash(_ cloud: CloudBackend) async throws {
        let key = "notizen.papierkorb-geleert"
        let today = Data(Date.now.formatted(.iso8601.year().month().day()).utf8)
        guard try cloud.replica.mirror.meta(key) != today else { return }
        if try await cloud.replica.maintain("notes", change: NotesCloudRules.expire) > 0 { rerun = true }
        try cloud.replica.mirror.setMeta(key, today)
    }

    private func handle(_ error: Error) {
        lastError = error.localizedDescription
        if Self.isOffline(error) {
            setConnection(.offline)
        } else if Self.isAuthProblem(error) {
            setConnection(.signedOut)
        } else {
            let since = failingSince ?? .now
            failingSince = since
            setConnection(.failing(since: since))
        }
    }

    private func setConnection(_ connection: SyncSnapshot.Connection) {
        snapshot.connection = connection
        refreshCounts()
    }

    func refreshCounts() {
        if let counts = try? store.counts() {
            snapshot.pending = counts.pending + participants.reduce(0) { $0 + $1.pendingCount() }
            snapshot.conflicts = counts.conflicts
        }
    }

    private static func isOffline(_ error: Error) -> Bool {
        guard let url = error as? URLError else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
                .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff].contains(url.code)
    }

    private static func isAuthProblem(_ error: Error) -> Bool {
        if case CloudAccountError.signedOut? = error as? CloudAccountError { return true }
        return false
    }
}
