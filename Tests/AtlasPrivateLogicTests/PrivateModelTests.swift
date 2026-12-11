import Foundation
import Testing
import GRDB
@testable import AtlasPrivateLogic

@MainActor
struct PrivateModelTests {
    @Test func everyTableSkipsBadRowsAndObservationRecovers() async throws {
        let store = try PrivateStore(PrivateDatabase(writer: DatabaseQueue()))
        let date = try PrivateDay.date("2026-10-05")
        let model = PrivateModel(store: store, now: date)
        var commits = 0
        model.onCommit = { commits += 1 }
        let tracker = PrivateTracker(title: "Z Test")
        try model.saveTracker(tracker)
        let intake = try model.recordIntake(trackerID: tracker.id, at: date, amount: nil)
        let weight = try model.recordWeight(at: date, kg: 80)
        let target = try model.setTarget(kg: 75, validFrom: "2026-10-05")
        #expect(commits == 4)
        #expect(model.todayIntakes(for: tracker.id).count == 1)
        try model.setArchived(tracker.id, archived: true)
        #expect(model.trackers.last?.id == tracker.id)
        #expect(model.activeTrackers.count == 1)
        #expect(throws: (any Error).self) { try model.recordIntake(trackerID: tracker.id, amount: 1) }
        #expect(commits == 5)
        // Eine gültige Zeile je Tabelle bleibt neben der beschädigten sichtbar.
        let good = PrivateTracker(title: "A Test")
        try model.saveTracker(good)
        _ = try model.recordIntake(trackerID: good.id, at: date, amount: 1)
        _ = try model.recordWeight(at: date, kg: 79)
        _ = try model.setTarget(kg: 74, validFrom: "2026-10-06")
        let badIDs = [privateKey(tracker.id), privateKey(intake), privateKey(weight), privateKey(target)]
        try await store.writer.write { db in
            for (table, id) in zip(PrivateTable.allCases, badIDs) {
                try db.execute(sql: "UPDATE \(table.local) SET format = 'unlesbar' WHERE id = ?", arguments: [id])
            }
        }
        // Änderungen desselben Tages kommen über die Speicherbeobachtung.
        for _ in 0..<100 {
            if model.loadError != nil && model.weights.count == 1 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.trackers.count == 2)
        #expect(model.intakes.count == 1); #expect(model.weights.count == 1); #expect(model.targets.count == 1)
        for id in badIDs { #expect(model.loadError?.contains(id) == true) }
        try await store.writer.write { db in
            for table in PrivateTable.allCases { try db.execute(sql: "UPDATE \(table.local) SET format = 1") }
        }
        for _ in 0..<100 {
            if model.loadError == nil && model.weights.count == 2 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.loadError == nil); #expect(model.weights.count == 2); #expect(model.intakes.count == 2)
        var changes = 0
        model.onStateChange = { changes += 1 }
        model.refreshDay(now: date)
        model.refreshDay(now: date.addingTimeInterval(86400))
        #expect(changes == 1)
        #expect(model.todayIntakes(for: good.id).isEmpty)
        #expect(model.currentTarget?.kg == 74)
    }
}
