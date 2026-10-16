import Foundation
import GRDB

extension GassiStore {
    /// Absichtlich ohne removeDuplicates: auch UPDATEs bei unveränderter Anzahl
    /// invalidieren Route und Anzeige. Abgleichs-Schreibvorgänge sind mit erfasst.
    func observeChanges() -> AsyncValueObservation<Int> {
        ValueObservation.tracking { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM gassi_walk")! +
                Int.fetchOne(db, sql: "SELECT COUNT(*) FROM gassi_route")! +
                Int.fetchOne(db, sql: "SELECT COUNT(*) FROM gassi_route_point")! +
                Int.fetchOne(db, sql: "SELECT COUNT(*) FROM local_meta")!
        }.values(in: writer)
    }
}

/// Günstiger Änderungsstempel einer Route; Anzeigen berechnen Strecke und Karte nur neu, wenn er sich ändert.
struct GassiRouteStamp: Equatable, Sendable {
    let pointCount: Int
    let editedAt: Double
    let deleted: Bool
}

extension GassiStore {
    func routeStamps() throws -> [UUID: GassiRouteStamp] {
        try writer.read { db in
            var stamps: [UUID: GassiRouteStamp] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT id, point_count, edited_at, deleted_at FROM gassi_route") {
                guard let id = UUID(uuidString: row["id"]) else { continue }
                stamps[id] = GassiRouteStamp(pointCount: row["point_count"], editedAt: row["edited_at"],
                                             deleted: (row["deleted_at"] as Double?) != nil)
            }
            return stamps
        }
    }
}

