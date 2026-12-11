import Foundation

/// Eine Zeile in iCloud: Tabelle, Kennung, Inhalt (JSON) und die iCloud-Systemfelder des gesehenen Stands.
struct CloudItem: Sendable, Equatable, Codable {
    let table: String
    let id: String
    let payload: Data
    let systemFields: Data?

    /// CKRecord.ID: ASCII, höchstens 255 Zeichen, kein führender Unterstrich (CloudKit SDK, CKRecordID.h).
    static func recordName(table: String, id: String) throws -> String {
        let name = table + "|" + id
        guard !table.isEmpty, !id.isEmpty, name.first != "_", name.utf8.count <= 255,
              name.unicodeScalars.allSatisfy({ $0.isASCII }) else {
            throw CloudCodingError.invalid("Ungültige CloudKit-Datensatzkennung")
        }
        return name
    }
}

enum CloudSaveResult: Sendable {
    case saved([CloudItem])
    /// Der atomare Batch hat nichts geändert. Vor einer neuen Entscheidung alles nachladen.
    case conflict
}

struct CloudChangePage: Sendable {
    var items: [CloudItem]
    var token: Data?
    var moreComing: Bool
}

/// Alle schreibenden Geräte müssen die globale Revisionszeile in denselben atomaren Batch aufnehmen.
/// Ohne diesen Vertrag schützt CloudKit nur einzelne UUIDs, nicht Regeln über mehrere Datensätze.
protocol CloudTransport: Sendable {
    /// Prüft eine vorhandene Zone und richtet das Abo ein. Legt eine fehlende Zone NICHT still neu an.
    func prepare() async throws
    func createZone() async throws
    func revision() async throws -> CloudItem?
    /// Alles oder nichts; sämtliche Systemfelder einschließlich Revision müssen noch passen.
    func save(_ items: [CloudItem]) async throws -> CloudSaveResult
    func changes(since token: Data?) async throws -> CloudChangePage
}

enum CloudTransportError: Error, Equatable {
    case tokenExpired
    case zoneMissing
    case batchTooLarge
}

enum CloudRevision {
    static let table = "atlas_system"
    static let id = "revision"
    // Bewusst begrenzte Transaktionen. Zu große Fachoperationen scheitern vor jeglichem Schreiben.
    static let maximumBatchCount = 200
    static func isRevision(_ item: CloudItem) -> Bool { item.table == table && item.id == id }
    static func generation(_ item: CloudItem) throws -> String {
        guard let generation = try CloudCoding.row(from: item.payload)["generation"]?.string else {
            throw CloudCodingError.invalid("iCloud-Revision ohne Generation")
        }
        return generation
    }
    /// Systemfelder sind ein opakes NSKeyedArchiver-Archiv, keine kanonische Versionskennung. Dieselbe
    /// CloudKit-Revision kann beim Direktabruf und im Änderungsstrom unterschiedliche Archivbytes besitzen.
    /// Jede atomare Änderung erzeugt eine neue commit-UUID; verglichen wird deshalb dieser semantische Inhalt.
    /// Die unveränderten Systemfelder bleiben ausschließlich der CAS-Nachweis beim tatsächlichen Schreiben.
    static func matches(_ left: CloudItem?, _ right: CloudItem?) throws -> Bool {
        guard let left, let right else { return left == nil && right == nil }
        guard isRevision(left), isRevision(right) else { throw CloudCodingError.invalid("Ungültige iCloud-Revisionszeile") }
        let a = try CloudCoding.row(from: left.payload), b = try CloudCoding.row(from: right.payload)
        guard a["generation"]?.string != nil, b["generation"]?.string != nil,
              a["commit"]?.string != nil, b["commit"]?.string != nil else {
            throw CloudCodingError.invalid("iCloud-Revision ohne Generation oder Commit-Kennung")
        }
        return a == b
    }

    static func next(_ current: CloudItem?) throws -> CloudItem {
        let generation = try current.map(generation) ?? UUID().uuidString
        return CloudItem(table: table, id: id,
                         payload: try CloudCoding.data(CloudJSON.object(["generation": .string(generation),
                                                                        "commit": .string(UUID().uuidString)])),
                         systemFields: current?.systemFields)
    }
}

/// Ersetzt den früheren Server: Die Bereiche rufen dieselben Schreibfunktionen (`push_*`) und lesen dieselben
/// Tabellen „seit Cursor“; entschieden wird auf dem Gerät gegen den iCloud-Stand, gelesen aus `CloudMirror`.
final class CloudReplica: @unchecked Sendable {
    let mirror: CloudMirror
    let transport: any CloudTransport
    let pushes: [String: CloudPush]
    private let clock: @Sendable () -> Date

    init(mirror: CloudMirror, transport: any CloudTransport, pushes: [CloudPush], clock: @escaping @Sendable () -> Date = { .now }) {
        self.mirror = mirror
        self.transport = transport
        self.pushes = Dictionary(uniqueKeysWithValues: pushes.map { ($0.rpc, $0) })
        self.clock = clock
    }

    private let serial = CloudSerial()

    // MARK: Vollständiger, revisionsgeprüfter Stand

    func refresh() async throws {
        await serial.acquire()
        defer { Task { await serial.release() } }
        try await refreshLocked()
    }

    private func refreshLocked() async throws {
        try await snapshot()
        // Die Warteschlange liegt dauerhaft in SQLite. Ein Abbruch nach beliebigem Batch verliert keine Zeile.
        var conflicts = 0
        while !(try mirror.recoveryEntries()).isEmpty {
            try Task.checkCancellation()
            let revision = try mirror.revision()
            var items: [CloudItem] = []
            var acknowledged: [(String, String)] = []
            for entry in try mirror.recoveryEntries() {
                acknowledged.append((entry.table, entry.id))
                let current = try mirror.entry(entry.table, id: entry.id)
                if try shouldRestore(entry.row, over: current?.row, generation: CloudRevision.generation(revision!)) {
                    var row = entry.row
                    // Versionsnummern bleiben beim Wiederaufbau erhalten. Nur eine anschließend unberührte
                    // Wiederaufbau-Fassung darf ein anderes Gerät durch seinen neueren bekannten Stand ersetzen.
                    row["_atlas_recovery_version"] = row["version"]
                    row["_atlas_recovery_generation"] = .string(try CloudRevision.generation(revision!))
                    items.append(CloudItem(table: entry.table, id: entry.id,
                                           payload: try CloudCoding.data(CloudJSON.object(row)), systemFields: current?.systemFields))
                }
                if acknowledged.count == CloudRevision.maximumBatchCount - 1 { break }
            }
            if items.isEmpty {
                guard try CloudRevision.matches(try await transport.revision(), revision) else {
                    conflicts += 1
                    if conflicts >= 8 { throw busy() }
                    try await snapshot(); continue
                }
                try mirror.acknowledgeRecovery(acknowledged)
                conflicts = 0
            } else if try await commit(items, revision: revision, recovery: acknowledged) {
                // Erst nach Cloud-Bestätigung und lokaler Übernahme wird die Warteschlange verkleinert.
                conflicts = 0
            } else {
                conflicts += 1
                if conflicts >= 8 { throw busy() }
            }
            try await snapshot()
        }
    }

    private func shouldRestore(_ previous: CloudRow, over current: CloudRow?, generation: String) throws -> Bool {
        guard let current else { return true }
        func content(_ row: CloudRow) -> CloudRow { row.filter { !$0.key.hasPrefix("_atlas_recovery_") } }
        if content(previous) == content(current) { return false }
        guard let oldVersion = previous["version"]?.int, let newVersion = current["version"]?.int else {
            throw recoveryConflict()
        }
        if newVersion > oldVersion { return false }
        if oldVersion > newVersion,
           current["_atlas_recovery_version"] == current["version"],
           current["_atlas_recovery_generation"] == .string(generation) { return true }
        // Gleiche Version mit anderem Inhalt oder neu bearbeitete Fassung einer älteren Kopie: keine Seite
        // still verwerfen. Cloud-Fassung und lokale Wiederaufbau-Warteschlange bleiben vollständig erhalten.
        throw recoveryConflict()
    }

    private func recoveryConflict() -> CloudPushError {
        CloudPushError(code: "40001", message: "iCloud-Wiederaufbau angehalten: Zwei Fassungen lassen sich nicht sicher zuordnen. Die lokalen Daten und die iCloud-Fassung bleiben erhalten.")
    }

    /// Vorher/nachher dieselbe Revision UND diese Revision vollständig im Änderungsstrom gesehen.
    /// Ein CAS auf genau diese Revision schützt anschließend die ganze fachliche Entscheidung.
    private func snapshot() async throws {
        for _ in 0..<12 {
            try Task.checkCancellation()
            do {
                try await transport.prepare()
                guard let before = try await transport.revision() else {
                    // Erstinstallation und bestehender Beta-Stand ohne Revision: nur die Sperrzeile anlegen.
                    _ = try await transport.save([CloudRevision.next(nil)])
                    continue
                }
                let generation = try CloudRevision.generation(before)
                if try mirror.meta("generation") != Data(generation.utf8) {
                    try mirror.beginRecovery(generation: generation)
                }
                while true {
                    let page = try await transport.changes(since: mirror.meta("token"))
                    try mirror.accept(page.items, token: page.token)
                    if !page.moreComing { break }
                }
                let after = try await transport.revision()
                if try CloudRevision.matches(before, after), try CloudRevision.matches(mirror.revision(), after) { return }
            } catch CloudTransportError.tokenExpired {
                try mirror.setMeta("token", nil)
            } catch CloudTransportError.zoneMissing {
                // Vor jeder Neuanlage sichern, auch nach Neustart oder erneutem Verlust während Wiederaufbau.
                try mirror.beginRecovery(generation: nil)
                try await transport.createZone()
            }
        }
        throw busy()
    }

    func changes(_ table: String, after: Int64, limit: Int) throws -> Data {
        try CloudCoding.data(CloudJSON.array(try mirror.changes(table, after: after, limit: limit).map(CloudJSON.object)))
    }

    func rows(_ table: String, id: String) throws -> Data {
        guard let entry = try mirror.entry(table, id: id) else { return Data("[]".utf8) }
        var row = entry.row
        row["change_seq"] = .number(Decimal(entry.changeSeq))
        return try CloudCoding.data(CloudJSON.array([.object(row)]))
    }

    // MARK: Schreiben

    /// Führt eine nachgebildete Schreibfunktion aus und liefert die Antwort im früheren Serverformat
    /// (`{"status": …, "record": …}`). Fehler tragen den Postgres-Code der Serverfunktion.
    func normalizedParams(_ rpc: String, params: Data) throws -> (CloudPush, CloudRow) {
        guard let push = pushes[rpc] else { throw CloudPushError(code: "PGRST202", message: "Unbekannte Funktion \(rpc)") }
        var normalized = CloudRow()
        for (key, value) in try CloudCoding.row(from: params) {
            guard let type = push.params[key] else { throw CloudPushError.invalid("\(rpc): unbekannter Parameter \(key)") }
            do { normalized[key] = try CloudCoding.normalize(value, as: type) }
            catch { throw CloudPushError.invalid("\(rpc): \(key): \(error.localizedDescription)") }
        }
        for key in push.params.keys where normalized[key] == nil { normalized[key] = .null }
        guard normalized["p_id"]?.string != nil else { throw CloudPushError.invalid("\(rpc): Kennung fehlt") }
        return (push, normalized)
    }

    func call(_ rpc: String, params: Data) async throws -> Data {
        let (push, normalized) = try normalizedParams(rpc, params: params)
        let id = normalized["p_id"]!.string!
        let answer: Reply = try await transact { mirror, now in
            let entry = try mirror.entry(push.table, id: id)
            let context = CloudPushContext(params: normalized, existing: entry?.row, now: now, lookup: mirror)
            switch try push.decide(context) {
            case .respond(let status, let record):
                return (Reply(status: status, row: record), [])
            case .write(let status, let record, let effects):
                var staged: [String: CloudItem] = [:]
                func stage(_ table: String, _ id: String, _ row: CloudRow) throws {
                    staged[table + "|" + id] = CloudItem(table: table, id: id,
                        payload: try CloudCoding.data(CloudJSON.object(row)), systemFields: try mirror.entry(table, id: id)?.systemFields)
                }
                try stage(push.table, id, record)
                for effect in effects {
                    let row = try staged[effect.table + "|" + effect.id].map { try CloudCoding.row(from: $0.payload) }
                        ?? mirror.entry(effect.table, id: effect.id)?.row
                    if let row, let changed = effect.change(row, now) { try stage(effect.table, effect.id, changed) }
                }
                return (Reply(status: status, row: record), Array(staged.values))
            }
        }
        return try response(answer.status, key: push.responseKey, record: answer.row, table: push.table, id: id)
    }

    private struct Reply: Sendable { let status: String; let row: CloudRow? }

    func transaction(_ decide: (CloudMirror, String) throws -> [CloudItem]) async throws {
        let _: Bool = try await transact { mirror, now in (true, try decide(mirror, now)) }
    }

    /// Wiederholt die ganze Entscheidung, niemals nur einzelne Folgeänderungen. Auch Antworten ohne Schreiben
    /// werden gegen die aktuelle Revision geprüft. So gelten etwa „bereits erledigt“ und Ablehnungen nicht veraltet.
    func transact<T: Sendable>(_ decide: (CloudMirror, String) throws -> (T, [CloudItem])) async throws -> T {
        await serial.acquire()
        defer { Task { await serial.release() } }
        for _ in 0..<8 {
            try Task.checkCancellation()
            try await refreshLocked()
            let revision = try mirror.revision()
            let decision: (T, [CloudItem])
            do { decision = try decide(mirror, CloudCoding.timestamp(clock())) }
            catch {
                if try CloudRevision.matches(try await transport.revision(), revision) { throw error }
                continue
            }
            if decision.1.isEmpty {
                if try CloudRevision.matches(try await transport.revision(), revision) { return decision.0 }
            } else if try await commit(decision.1, revision: revision) {
                return decision.0
            }
        }
        throw busy()
    }

    private func commit(_ items: [CloudItem], revision: CloudItem?, recovery: [(String, String)] = []) async throws -> Bool {
        guard revision != nil, items.count < CloudRevision.maximumBatchCount,
              Set(items.map { $0.table + "|" + $0.id }).count == items.count,
              !items.contains(where: CloudRevision.isRevision) else { throw CloudTransportError.batchTooLarge }
        switch try await transport.save(items + [CloudRevision.next(revision)]) {
        case .conflict: return false
        case .saved(let saved):
            guard saved.count == items.count + 1,
                  Set(saved.map { $0.table + "|" + $0.id }) == Set((items + [revision!]).map { $0.table + "|" + $0.id }) else {
                throw CloudCodingError.invalid("Unvollständige iCloud-Bestätigung")
            }
            try mirror.accept(saved, recovery: recovery)
            return true
        }
    }

    func maintain(_ table: String, change: (CloudRow, String) -> CloudRow?) async throws -> Int {
        try await refresh()
        var count = 0
        let now = CloudCoding.timestamp(clock())
        for original in try mirror.rows(table) {
            guard let id = original["id"]?.string, change(original, now) != nil else { continue }
            let changed: Bool = try await transact { mirror, now in
                guard let entry = try mirror.entry(table, id: id), let row = change(entry.row, now) else { return (false, []) }
                return (true, [CloudItem(table: table, id: id, payload: try CloudCoding.data(CloudJSON.object(row)), systemFields: entry.systemFields)])
            }
            if changed { count += 1 }
        }
        return count
    }

    private func busy() -> CloudPushError {
        CloudPushError(code: "40001", message: "iCloud-Stand ändert sich laufend; später erneut versuchen.")
    }

    func response(_ status: String, key: String, record: CloudRow?, table: String, id: String) throws -> Data {
        var body: CloudRow = ["status": .string(status)]
        if var record {
            let seq = try record["id"]?.string.flatMap { try mirror.entry(table, id: $0)?.changeSeq }
            record["change_seq"] = seq.map { .number(Decimal($0)) } ?? .number(0)
            body[key] = .object(record)
        } else {
            body[key] = .null
        }
        return try CloudCoding.data(CloudJSON.object(body))
    }
}

/// Serialisiert die Nutzung eines Mirrors auch über Suspensionen hinweg.
private actor CloudSerial {
    private var held = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    func acquire() async {
        if !held { held = true; return }
        await withCheckedContinuation { waiting.append($0) }
    }
    func release() {
        if waiting.isEmpty { held = false } else { waiting.removeFirst().resume() }
    }
}
