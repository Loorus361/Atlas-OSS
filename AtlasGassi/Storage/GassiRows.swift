import Foundation
import GRDB

enum GassiFormat { static let current = 1 }

protocol GassiRow: Codable, Equatable, Sendable, FetchableRecord, PersistableRecord {
    var id: String { get }
    var format: Int { get set }
    var server_version: Int { get set }
    var edited_at: Double { get set }
    var deleted_at: Double? { get set }
    var pending: Bool { get set }
}

struct StoredGassiWalkRow: GassiRow {
    static let databaseTableName = "gassi_walk"
    var id: String
    var format = GassiFormat.current
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var started_at: Double
    var ended_at: Double?
    var time_zone: String
    var pauses: String
    var motivation: Double?
    var lameness: Double?
    var elevator: String?
    var hallway: String?
    var courtyard: String?
    var notes: String
    var food_before: Bool?
    var with_izzy: Bool?
    var route_requested: Bool
    var extra: String
    /// Issue #62: `live`/`manual` bzw. `gps`/`drawn`/`corrected`; NULL = nicht erfasst (Migration v3).
    var entry_kind: String?
    var route_source: String?

    /// Kennzeichen, die nur `push_gassi_walk_v2` (Servermigration 008) überträgt.
    var hasKinds: Bool { entry_kind != nil || route_source != nil }
    /// Kennzeichen mit eigener Bedeutung (nachgetragen, nachgezeichnet, korrigiert): Ohne 008 bleibt die Runde lokal
    /// ausstehend, statt sie ohne Kennzeichen hochzuladen.
    var hasMarkedKinds: Bool {
        entry_kind.map { $0 != GassiEntryKind.live.rawValue } ?? false
            || route_source.map { $0 != GassiRouteSource.gps.rawValue } ?? false
    }

    init(_ walk: GassiWalk) throws {
        try walk.validate()
        entry_kind = walk.entryKind?.rawValue; route_source = walk.routeSource?.rawValue
        id = gassiKey(walk.id); started_at = walk.startedAt.timeIntervalSince1970
        ended_at = walk.endedAt?.timeIntervalSince1970; time_zone = walk.timeZoneID
        pauses = try GassiPauseWire.encode(walk.pauses)
        motivation = walk.motivation; lameness = walk.lameness
        elevator = walk.elevator?.rawValue; hallway = walk.hallway?.rawValue; courtyard = walk.courtyard?.rawValue
        notes = walk.notes; food_before = walk.foodBefore; with_izzy = walk.withIzzy
        route_requested = walk.routeRequested; extra = walk.extra
    }

    func walk() throws -> GassiWalk {
        guard let id = UUID(uuidString: id) else { throw GassiWalkError.missing }
        func checkpoint(_ raw: String?) throws -> GassiCheckpoint? {
            guard let raw else { return nil }
            guard let value = GassiCheckpoint(rawValue: raw) else { throw GassiWalkError.newerFormat }
            return value
        }
        var walk = GassiWalk(id: id, startedAt: Date(timeIntervalSince1970: started_at),
                            endedAt: ended_at.map(Date.init(timeIntervalSince1970:)),
                            timeZoneID: time_zone, recordRoute: route_requested,
                            pauses: try GassiPauseWire.decode(pauses))
        // Unbekannte Kennzeichen stammen aus einer neueren Version: nicht lesen, nicht überschreiben.
        if let entry_kind {
            guard let kind = GassiEntryKind(rawValue: entry_kind) else { throw GassiWalkError.newerFormat }
            walk.entryKind = kind
        }
        if let route_source {
            guard let source = GassiRouteSource(rawValue: route_source) else { throw GassiWalkError.newerFormat }
            walk.routeSource = source
        }
        walk.motivation = motivation; walk.lameness = lameness
        walk.elevator = try checkpoint(elevator); walk.hallway = try checkpoint(hallway)
        walk.courtyard = try checkpoint(courtyard)
        walk.notes = notes; walk.foodBefore = food_before; walk.withIzzy = with_izzy; walk.extra = extra
        try walk.validate()
        return walk
    }
}

struct StoredGassiRouteRow: GassiRow {
    static let databaseTableName = "gassi_route"
    var id: String
    var format = GassiFormat.current
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var point_count = 0
    var current_segment: String
}

struct StoredGassiPointRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "gassi_route_point"
    var walk_id: String
    var idx: Int
    var t: Double
    var lat: Double
    var lon: Double
    var acc: Double
    var segment: String

    init(_ point: GassiRoutePoint, walkID: String, index: Int) {
        walk_id = walkID; idx = index; t = point.timestamp.timeIntervalSince1970
        lat = point.latitude; lon = point.longitude; acc = point.horizontalAccuracy
        segment = gassiKey(point.segmentID)
    }
    func point() throws -> GassiRoutePoint {
        guard let id = UUID(uuidString: segment) else { throw GassiRouteError.invalidRoute }
        return GassiRoutePoint(timestamp: Date(timeIntervalSince1970: t), latitude: lat,
                               longitude: lon, horizontalAccuracy: acc, segmentID: id)
    }
}

// Bestätigter Serverstand; unbekannte Formate bleiben gespeichert, aber unsichtbar.
extension StoredGassiWalkRow {
    init(id: String, format: Int, server_version: Int, edited_at: Double, deleted_at: Double?,
         started_at: Double, ended_at: Double?, time_zone: String, pauses: String,
         motivation: Double?, lameness: Double?, elevator: String?, hallway: String?, courtyard: String?,
         notes: String, food_before: Bool?, with_izzy: Bool?, route_requested: Bool, extra: String,
         entry_kind: String? = nil, route_source: String? = nil) {
        self.entry_kind = entry_kind; self.route_source = route_source
        self.id = id; self.format = format; self.server_version = server_version
        self.edited_at = edited_at; self.deleted_at = deleted_at; pending = false
        self.started_at = started_at; self.ended_at = ended_at; self.time_zone = time_zone; self.pauses = pauses
        self.motivation = motivation; self.lameness = lameness
        self.elevator = elevator; self.hallway = hallway; self.courtyard = courtyard
        self.notes = notes; self.food_before = food_before; self.with_izzy = with_izzy
        self.route_requested = route_requested; self.extra = extra
    }
}
