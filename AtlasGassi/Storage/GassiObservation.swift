import Foundation
import GRDB

extension GassiStore {
    /// Absichtlich ohne removeDuplicates: auch UPDATEs bei unveränderter Anzahl
    /// invalidieren Route und Anzeige. Abgleichs-Schreibvorgänge sind mit erfasst.
    func observeChanges() -> AsyncValueObservation<Int> {
        ValueObservation.tracking { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM gassi_walk")! +
                Int.fetchOne(db, sql: "SELECT COUNT(*) FROM gassi_route")! +
                Int.fetchOne(db, sql: "SELECT COUNT(*) FROM gassi_route_point")!
        }.values(in: writer)
    }
}
