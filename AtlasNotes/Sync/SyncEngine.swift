import Foundation
import Network
import Observation
import Supabase

/// Weiterer Datenbereich (z. B. Rosie), der Anmeldung, Anstöße und Statusanzeige des Abgleichs mitbenutzt.
/// Eine gemeinsame Gegenstelle (Server bzw. iCloud), damit sich zwei Anmeldungen nicht gegenseitig abmelden.
@MainActor protocol SyncParticipant: AnyObject {
    /// Kurzer, dauerhafter Name für Merkzeichen (z. B. „privat“).
    var name: String { get }
    /// Tabellen für Echtzeit-Signale des Servers; über iCloud kommt ein gemeinsames Signal.
    var realtimeTables: [String] { get }
    func sync(using backend: any SyncBackend) async throws
    func pendingCount() -> Int
    /// Vollständiger Altbestand, einschließlich Löschvermerken, vor dem ersten iCloud-Abgleich.
    func legacyCloudRows() throws -> [CloudLegacyRecord]
    /// Nach erfolgreichem Import lokale Versand- und Lesestände auf die neue Gegenstelle ausrichten.
    func prepareForCloud(versions: [String: [String: Int]]) throws
}

/// Gegenstelle laut Build-Einstellung `AtlasSyncBackend` (`icloud` oder `server`).
enum SyncMode: String, Sendable {
    case server, icloud
    static let current: SyncMode = {
        let value = (Bundle.main.infoDictionary?["AtlasSyncBackend"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        return SyncMode(rawValue: value) ?? .server
    }()
}



/// Ablauf des Abgleichs: erst ausstehende Änderungen hochladen, dann alles seit dem letzten Stand lesen.
/// Anstöße: App aktiv, Netzwechsel, lokale Änderung, Echtzeit-Signal, Ziehen zum Aktualisieren, etwa jede Minute.
@MainActor @Observable
final class SyncEngine {
    private(set) var snapshot = SyncSnapshot(connection: .notConfigured, lastSuccess: nil, pending: 0, conflicts: 0)
    private(set) var isSyncing = false
    private(set) var lastError: String?
    private(set) var lastAttempt: Date?
    var signedInEmail: String? { server?.signedInEmail() }
    var serverHost: String? { server?.config.url.host() }
    /// Abgleich über iCloud statt über den eigenen Server.
    var usesICloud: Bool { mode == .icloud }
    private let mode: SyncMode

    private let store: NotesStore
    private let server: NotesServer?
    private let cloud: CloudBackend?
    private var serverBackend: ServerBackend?
    private var participants: [any SyncParticipant] = []
    private var rerun = false
    private var failingSince: Date?
    private var active = false
    private var loopTask: Task<Void, Never>?
    private var realtimeTask: Task<Void, Never>?
    /// Tabellen des laufenden Echtzeitkanals.
    private var subscribedTables: [String] = []
    /// Während ein alter Kanal entfernt wird, startet kein neuer (gleicher Kanalname).
    private var realtimeRemovals = 0
    /// Zählt Kanalversuche; ein überholter Versuch fasst den aktuellen Kanal nicht mehr an.
    private var realtimeGeneration = 0
    private var channel: RealtimeChannelV2?
    private var debounce: Task<Void, Never>?
    private let pathMonitor = NWPathMonitor()

    static let interval: Duration = .seconds(60)
    /// Prüfhilfe: `ATLAS_NOTES_OFFLINE=1` verhält sich wie fehlendes Netz (Offline- und Konflikttests).
    private let simulateOffline = ProcessInfo.processInfo.environment["ATLAS_NOTES_OFFLINE"] == "1"

    init(store: NotesStore, config: ServerConfig? = .current, mode: SyncMode = .current) {
        self.store = store
        self.mode = mode
        switch mode {
        case .server:
            server = config.map(NotesServer.init)
            cloud = nil
        case .icloud:
            server = nil
            do { cloud = try CloudBackend.makeDefault() } catch {
                cloud = nil
                lastError = "iCloud-Abgleich nicht verfügbar: \(error.localizedDescription)"
                failingSince = .now
            }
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
        if realtimeTask != nil { stopRealtime(); startRealtime() }
    }

    // MARK: Anstöße

    func becameActive() {
        Task { await syncNow() }
        guard !active else { return }
        active = true
        loopTask?.cancel()
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.interval)
                await self?.syncNow()
            }
        }
        startRealtime()
    }

    func becameInactive() {
        active = false
        loopTask?.cancel(); loopTask = nil
        stopRealtime()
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

    // MARK: Anmeldung

    func signIn(email: String, password: String) async throws {
        guard let server else { return }
        try await server.signIn(email: email, password: password)
        startRealtime()
        await syncNow()
    }

    func signOut() async {
        guard let server else { return }
        stopRealtime()
        try? await server.signOut()
        await syncNow()
    }

    // MARK: Ablauf

    private func runOnce() async {
        lastAttempt = .now
        if usesICloud && cloud == nil {
            setConnection(.failing(since: failingSince ?? .now))
            return
        }
        let backend: any SyncBackend
        if let cloud {
            if simulateOffline { return handle(URLError(.notConnectedToInternet)) }
            backend = cloud
        } else {
            guard let server else { return setConnection(.notConfigured) }
            guard server.isSignedIn else { return setConnection(.signedOut) }
            if simulateOffline { return handle(URLError(.notConnectedToInternet)) }
            if serverBackend == nil { serverBackend = ServerBackend(client: server.client) }
            backend = serverBackend!
        }
        do {
            if let cloud { try await prepareCloud(cloud) }
            // Eine vom Server abgewiesene Notiz darf den Abgleich der übrigen nicht blockieren.
            var rejected: Error?
            for note in try store.uploadQueue() {
                let sent = NoteMerge.Sent(content: note.content, baseVersion: note.serverVersion)
                do {
                    let result = try await backend.pushNote(note)
                    try store.applyPush(note.id, sent: sent, result: result)
                    if result == .missing { rerun = true }
                } catch let error as PostgrestError where !Self.isAuthProblem(error) {
                    rejected = error
                }
            }
            while true {
                let cursor = try store.cursor()
                let rows = try await backend.noteChanges(after: cursor)
                try store.applyServer(rows)
                if rows.count < NotesServer.pageSize { break }
            }
            for participant in participants { try await participant.sync(using: backend) }
            if let cloud { try await expireTrash(cloud) }
            if let rejected { throw rejected }
            failingSince = nil
            lastError = nil
            snapshot.lastSuccess = .now
            setConnection(.reachable)
        } catch {
            handle(error)
        }
        // Auch wenn nur ein Bereich scheitert (z. B. Privat vor der Servermigration), Echtzeit für die übrigen
        // wieder aufnehmen; ohne Verbindung oder Anmeldung wartet der Kanal auf den nächsten Abgleich.
        if cloud == nil, snapshot.connection != .offline, snapshot.connection != .signedOut { await refreshRealtime() }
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

    /// Ersetzt die tägliche Papierkorb-Leerung des Servers: einmal am Tag auf irgendeinem Gerät.
    private func expireTrash(_ cloud: CloudBackend) async throws {
        let key = "notizen.papierkorb-geleert"
        let today = Data(Date.now.formatted(.iso8601.year().month().day()).utf8)
        guard try cloud.replica.mirror.meta(key) != today else { return }
        if try await cloud.replica.maintain("notes", change: NotesCloudRules.expire) > 0 { rerun = true }
        try cloud.replica.mirror.setMeta(key, today)
    }

    /// Baut den Kanal neu auf, wenn sich die Tabellenliste geändert hat (ein Bereich meldet seine Tabellen erst
    /// nach dem ersten erfolgreichen Abgleich), und startet einen gescheiterten Kanal erneut.
    private func refreshRealtime() async {
        // Den alten Kanal erst vollständig entfernen: Supabase verwendet sonst dasselbe Kanalobjekt weiter.
        if realtimeTask != nil, realtimeTableList() != subscribedTables { await removeRealtime() }
        startRealtime()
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
        if error is AuthError { return true }
        if case CloudAccountError.signedOut? = error as? CloudAccountError { return true }
        // PGRST301 ungültiges, PGRST303 abgelaufenes Token; 42501 ohne Nutzertoken (anonym).
        if let pg = error as? PostgrestError, ["PGRST301", "PGRST303", "42501"].contains(pg.code) { return true }
        return false
    }

    // MARK: Echtzeit

    private func realtimeTableList() -> [String] { ["notes"] + participants.flatMap(\.realtimeTables) }

    private func startRealtime() {
        guard cloud == nil, let server, server.isSignedIn, realtimeTask == nil, realtimeRemovals == 0, active, !simulateOffline else { return }
        let tables = realtimeTableList()
        subscribedTables = tables
        realtimeGeneration += 1
        let generation = realtimeGeneration
        realtimeTask = Task { [weak self] in
            let (channel, streams) = await server.changeSignals(tables: tables)
            guard await self?.adoptChannel(channel, generation: generation) == true else { return }
            do {
                try await channel.subscribeWithError()
            } catch {
                // Neuer Versuch beim nächsten Abgleich; bis dahin genügt das Minutenintervall.
                await self?.realtimeFailed(generation: generation)
                return
            }
            await withTaskGroup(of: Void.self) { group in
                for stream in streams {
                    group.addTask { for await _ in stream { await self?.syncNow() } }
                }
            }
        }
    }

    private func adoptChannel(_ channel: RealtimeChannelV2, generation: Int) -> Bool {
        guard generation == realtimeGeneration else { return false }
        self.channel = channel
        return true
    }

    /// Räumt nur den eigenen, noch aktuellen Versuch ab. Ein überholter Versuch (Kanal inzwischen entfernt und
    /// neu aufgebaut) darf den gleichnamigen neuen Kanal nicht entfernen.
    private func realtimeFailed(generation: Int) async {
        guard generation == realtimeGeneration else { return }
        realtimeGeneration += 1
        realtimeTask = nil
        let old = channel
        channel = nil
        guard let old, let server else { return }
        realtimeRemovals += 1
        defer { realtimeRemovals -= 1 }
        await server.client.removeChannel(old)
    }

    /// Wie `stopRealtime`, wartet aber, bis der Server den Kanal entfernt hat.
    private func removeRealtime() async {
        realtimeRemovals += 1
        defer { realtimeRemovals -= 1 }
        realtimeGeneration += 1
        realtimeTask?.cancel(); realtimeTask = nil
        let old = channel
        channel = nil
        if let old, let server { await server.client.removeChannel(old) }
    }

    private func stopRealtime() {
        realtimeGeneration += 1
        realtimeTask?.cancel(); realtimeTask = nil
        if let channel, let server {
            // Bis der alte Kanal entfernt ist, startet kein gleichnamiger neuer; den Neuaufbau übernimmt der
            // nächste Abgleich (Aktivieren und Anmelden stoßen ihn sofort an).
            realtimeRemovals += 1
            Task { @MainActor [weak self] in
                await server.client.removeChannel(channel)
                self?.realtimeRemovals -= 1
            }
        }
        channel = nil
    }
}
