import Foundation
import Network
import Observation
import Supabase

/// Weiterer Datenbereich (z. B. Rosie), der Anmeldung, Anstöße und Statusanzeige des Abgleichs mitbenutzt.
/// Eine gemeinsame Serververbindung, damit sich zwei Anmeldungen beim Erneuern nicht gegenseitig abmelden.
@MainActor protocol SyncParticipant: AnyObject {
    var realtimeTables: [String] { get }
    func sync(using client: SupabaseClient) async throws
    func pendingCount() -> Int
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

    private let store: NotesStore
    private let server: NotesServer?
    private var participants: [any SyncParticipant] = []
    private var rerun = false
    private var failingSince: Date?
    private var active = false
    private var loopTask: Task<Void, Never>?
    private var realtimeTask: Task<Void, Never>?
    /// Tabellen des laufenden Echtzeitkanals.
    private var subscribedTables: [String] = []
    /// Während der alte Kanal entfernt wird, startet kein neuer (gleicher Kanalname).
    private var removingRealtime = false
    private var channel: RealtimeChannelV2?
    private var debounce: Task<Void, Never>?
    private let pathMonitor = NWPathMonitor()

    static let interval: Duration = .seconds(60)
    /// Prüfhilfe: `ATLAS_NOTES_OFFLINE=1` verhält sich wie fehlendes Netz (Offline- und Konflikttests).
    private let simulateOffline = ProcessInfo.processInfo.environment["ATLAS_NOTES_OFFLINE"] == "1"

    init(store: NotesStore, config: ServerConfig? = .current) {
        self.store = store
        server = config.map(NotesServer.init)
        refreshCounts()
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
        guard let server else { return setConnection(.notConfigured) }
        guard server.isSignedIn else { return setConnection(.signedOut) }
        if simulateOffline { return handle(URLError(.notConnectedToInternet)) }
        do {
            // Eine vom Server abgewiesene Notiz darf den Abgleich der übrigen nicht blockieren.
            var rejected: Error?
            for note in try store.uploadQueue() {
                let sent = NoteMerge.Sent(content: note.content, baseVersion: note.serverVersion)
                do {
                    let result = try await server.push(note)
                    try store.applyPush(note.id, sent: sent, result: result)
                    if result == .missing { rerun = true }
                } catch let error as PostgrestError where !Self.isAuthProblem(error) {
                    rejected = error
                }
            }
            while true {
                let cursor = try store.cursor()
                let rows = try await server.fetchChanges(after: cursor)
                try store.applyServer(rows)
                if rows.count < NotesServer.pageSize { break }
            }
            for participant in participants { try await participant.sync(using: server.client) }
            if let rejected { throw rejected }
            failingSince = nil
            lastError = nil
            snapshot.lastSuccess = .now
            setConnection(.reachable)
            // Ein Bereich kann seine Tabellen erst nach dem ersten erfolgreichen Abgleich melden (Privat vor der
            // Servermigration); dann den Kanal mit der neuen Tabellenliste neu aufbauen.
            // Den alten Kanal erst vollständig entfernen: Supabase verwendet sonst dasselbe Kanalobjekt weiter.
            if realtimeTask != nil, realtimeTableList() != subscribedTables { await removeRealtime() }
            startRealtime()
        } catch {
            handle(error)
        }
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
        // PGRST301 ungültiges, PGRST303 abgelaufenes Token; 42501 ohne Nutzertoken (anonym).
        if let pg = error as? PostgrestError, ["PGRST301", "PGRST303", "42501"].contains(pg.code) { return true }
        return false
    }

    // MARK: Echtzeit

    private func realtimeTableList() -> [String] { ["notes"] + participants.flatMap(\.realtimeTables) }

    private func startRealtime() {
        guard let server, server.isSignedIn, realtimeTask == nil, !removingRealtime, active, !simulateOffline else { return }
        let tables = realtimeTableList()
        subscribedTables = tables
        realtimeTask = Task { [weak self] in
            let (channel, streams) = await server.changeSignals(tables: tables)
            await MainActor.run { self?.channel = channel }
            do {
                try await channel.subscribeWithError()
            } catch {
                // Neuer Versuch beim nächsten erfolgreichen Abgleich; bis dahin genügt das Minutenintervall.
                await server.client.removeChannel(channel)
                await MainActor.run { self?.realtimeTask = nil; self?.channel = nil }
                return
            }
            await withTaskGroup(of: Void.self) { group in
                for stream in streams {
                    group.addTask { for await _ in stream { await self?.syncNow() } }
                }
            }
        }
    }

    /// Wie `stopRealtime`, wartet aber, bis der Server den Kanal entfernt hat.
    private func removeRealtime() async {
        removingRealtime = true
        defer { removingRealtime = false }
        realtimeTask?.cancel(); realtimeTask = nil
        let old = channel
        channel = nil
        if let old, let server { await server.client.removeChannel(old) }
    }

    private func stopRealtime() {
        realtimeTask?.cancel(); realtimeTask = nil
        if let channel, let server {
            Task { await server.client.removeChannel(channel) }
        }
        channel = nil
    }
}
