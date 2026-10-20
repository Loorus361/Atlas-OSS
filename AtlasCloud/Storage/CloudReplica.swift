import Foundation

/// Eine Zeile in iCloud: Tabelle, Kennung, Inhalt (JSON) und die iCloud-Systemfelder des gesehenen Stands.
struct CloudItem: Sendable, Equatable {
    let table: String
    let id: String
    let payload: Data
    let systemFields: Data?
}

enum CloudSaveResult: Sendable {
    case saved(systemFields: Data)
    /// In iCloud liegt inzwischen ein anderer Stand (oder die Zeile existiert schon); geliefert wird dieser.
    case conflict(CloudItem)
}

struct CloudChangePage: Sendable {
    var items: [CloudItem]
    var token: Data?
    var moreComing: Bool
}

/// Zugriff auf iCloud. Die Umsetzung mit CloudKit liegt in `CloudKitTransport`; Prüfungen verwenden einen Ersatz.
protocol CloudTransport: Sendable {
    /// Legt die Zone und das Änderungsabo an, falls nötig.
    func prepare() async throws
    /// Speichert nur, wenn iCloud noch den Stand von `systemFields` hat (ohne Systemfelder: nur neu anlegen).
    func save(_ item: CloudItem) async throws -> CloudSaveResult
    /// Änderungen seit `token`; `nil` liest alles.
    func changes(since token: Data?) async throws -> CloudChangePage
}

enum CloudTransportError: Error, Equatable {
    /// Das Änderungszeichen ist abgelaufen; alles neu lesen.
    case tokenExpired
    /// Die Zone fehlt (z. B. iCloud-Daten der App gelöscht); neu anlegen und den bekannten Stand hochladen.
    case zoneMissing
}

/// Ersetzt den früheren Server: Die Bereiche rufen dieselben Schreibfunktionen (`push_*`) und lesen dieselben
/// Tabellen „seit Cursor“; entschieden wird auf dem Gerät gegen den iCloud-Stand, gelesen aus `CloudMirror`.
final class CloudReplica: @unchecked Sendable {
    let mirror: CloudMirror
    let transport: any CloudTransport
    private let pushes: [String: CloudPush]
    private let clock: @Sendable () -> Date

    init(mirror: CloudMirror, transport: any CloudTransport, pushes: [CloudPush], clock: @escaping @Sendable () -> Date = { .now }) {
        self.mirror = mirror
        self.transport = transport
        self.pushes = Dictionary(uniqueKeysWithValues: pushes.map { ($0.rpc, $0) })
        self.clock = clock
    }

    // MARK: Lesen

    /// Holt alle iCloud-Änderungen seit dem letzten Stand in die Abbildung. Vor jedem Abgleichsdurchlauf.
    func refresh() async throws {
        try await transport.prepare()
        while true {
            let token = try mirror.meta("token")
            let page: CloudChangePage
            do {
                page = try await transport.changes(since: token)
            } catch CloudTransportError.tokenExpired {
                try mirror.setMeta("token", nil)
                continue
            } catch CloudTransportError.zoneMissing {
                try await restoreZone()
                continue
            }
            try await mirror.writer.write { db in
                for item in page.items {
                    let row = try CloudCoding.row(from: item.payload)
                    try CloudMirror.store(item.table, id: item.id, row: row, systemFields: item.systemFields, in: db)
                }
                if let token = page.token { try CloudMirror.setMeta("token", token, in: db) }
            }
            if !page.moreComing { return }
        }
    }

    /// Die Zone fehlt in iCloud (gelöscht oder zurückgesetzt): Der zuletzt bekannte Stand wird neu hochgeladen,
    /// damit kein Gerät Daten verliert. Bestehende neuere Fassungen in iCloud bleiben (nur Neuanlage).
    private func restoreZone() async throws {
        try mirror.forgetSystemFields()
        try mirror.setMeta("token", nil)
        try await transport.prepare()
        for entry in try mirror.allEntries() {
            let item = CloudItem(table: entry.table, id: entry.id, payload: try CloudCoding.data(CloudJSON.object(entry.row)), systemFields: nil)
            switch try await transport.save(item) {
            case .saved(let fields): try mirror.store(entry.table, id: entry.id, row: entry.row, systemFields: fields)
            case .conflict(let current): try adopt(current)
            }
        }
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
    func call(_ rpc: String, params: Data) async throws -> Data {
        guard let push = pushes[rpc] else { throw CloudPushError(code: "PGRST202", message: "Unbekannte Funktion \(rpc)") }
        let raw = try CloudCoding.row(from: params)
        var normalized = CloudRow()
        for (key, value) in raw {
            guard let type = push.params[key] else { throw CloudPushError.invalid("\(rpc): unbekannter Parameter \(key)") }
            normalized[key] = try CloudCoding.normalize(value, as: type)
        }
        for key in push.params.keys where normalized[key] == nil { normalized[key] = .null }
        guard let id = normalized["p_id"]?.string else { throw CloudPushError.invalid("\(rpc): Kennung fehlt") }
        // Trifft das Speichern auf einen neueren iCloud-Stand, wird mit diesem neu entschieden (wie der Server unter
        // seiner Sperre). Mehr als einige Runden bedeuten ein dauerhaftes Problem; dann scheitert der Durchlauf.
        for _ in 0..<5 {
            let entry = try mirror.entry(push.table, id: id)
            let context = CloudPushContext(params: normalized, existing: entry?.row, now: CloudCoding.timestamp(clock()), lookup: mirror)
            switch try push.decide(context) {
            case .respond(let status, let record):
                return try response(status, key: push.responseKey, record: record, table: push.table, id: id)
            case .write(let status, let record, let effects):
                let item = CloudItem(table: push.table, id: id, payload: try CloudCoding.data(CloudJSON.object(record)),
                                     systemFields: entry?.systemFields)
                switch try await transport.save(item) {
                case .saved(let fields):
                    try mirror.store(push.table, id: id, row: record, systemFields: fields)
                    for effect in effects { try await apply(effect) }
                    return try response(status, key: push.responseKey, record: record, table: push.table, id: id)
                case .conflict(let current):
                    try adopt(current)
                }
            }
        }
        throw CloudPushError(code: "40001", message: "\(rpc): iCloud-Stand ändert sich laufend; später erneut versuchen.")
    }

    /// Übernimmt eine Schreibfolge, die sich ohne Parameter auf vorhandene Zeilen bezieht (z. B. Papierkorb leeren).
    /// `change` liefert für eine Zeile die neue Fassung oder `nil`; Konflikte werden mit dem neueren Stand wiederholt.
    func maintain(_ table: String, change: (CloudRow, String) -> CloudRow?) async throws -> Int {
        var changed = 0
        for original in try mirror.rows(table) {
            guard let id = original["id"]?.string else { continue }
            if try await apply(table, id: id, change: change) { changed += 1 }
        }
        return changed
    }

    private func apply(_ effect: CloudEffect) async throws {
        _ = try await apply(effect.table, id: effect.id, change: effect.change)
    }

    /// Wendet eine Änderung auf den aktuellen iCloud-Stand einer Zeile an; bei neuerem Stand erneut.
    private func apply(_ table: String, id: String, change: (CloudRow, String) -> CloudRow?) async throws -> Bool {
        do {
            for _ in 0..<5 {
                guard let entry = try mirror.entry(table, id: id),
                      let next = change(entry.row, CloudCoding.timestamp(clock())) else { return false }
                let item = CloudItem(table: table, id: id, payload: try CloudCoding.data(CloudJSON.object(next)), systemFields: entry.systemFields)
                switch try await transport.save(item) {
                case .saved(let fields):
                    try mirror.store(table, id: id, row: next, systemFields: fields)
                    return true
                case .conflict(let current):
                    try adopt(current)
                }
            }
        }
        throw CloudPushError(code: "40001", message: "\(table): iCloud-Stand ändert sich laufend; später erneut versuchen.")
    }

    private func adopt(_ item: CloudItem) throws {
        try mirror.store(item.table, id: item.id, row: try CloudCoding.row(from: item.payload), systemFields: item.systemFields)
    }

    private func response(_ status: String, key: String, record: CloudRow?, table: String, id: String) throws -> Data {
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
