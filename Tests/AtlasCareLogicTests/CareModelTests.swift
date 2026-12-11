import Foundation
import Testing
import GRDB
@testable import AtlasCareLogic

@MainActor
struct CareModelTests {
    @Test func invalidTaskDoesNotHideValidDataAndObservationRecovers() async throws {
        let store = try CareStore(CareDatabase(writer: DatabaseQueue()))
        let good = CareTask(title: "Gut", schedule: .interval(count: 1, unit: .day), startDay: "2026-09-28")
        let bad = CareTask(title: "Defekt", schedule: .weekdays([.monday]), startDay: "2026-09-28")
        try store.saveTask(good); try store.saveTask(bad)
        let day = try CareDay.date("2026-09-28")
        _ = try store.complete(good.id, at: day)
        _ = try store.recordWeight(at: day, kg: 12)
        _ = try store.setTarget(kg: 11, validFrom: good.startDay)
        try await store.writer.write { db in
            try db.execute(sql: "UPDATE care_task SET weekdays = 'invalid-json' WHERE id = ?", arguments: [careKey(bad.id)])
        }
        let model = CareModel(store: store, now: day)
        #expect(model.tasks.map(\.id) == [good.id])
        #expect(model.weights.count == 1)
        #expect(model.targets.count == 1)
        #expect(model.recentCompletions.count == 1)
        #expect(model.loadError?.contains(careKey(bad.id)) == true)
        model.refreshDay(now: day)
        #expect(model.loadError != nil)
        // Bestehende Beobachtung darf trotz defekter Zeile weiterlaufen und die Reparatur anzeigen.
        try await store.writer.write { db in
            try db.execute(sql: "UPDATE care_task SET weekdays = '[1]' WHERE id = ?", arguments: [careKey(bad.id)])
        }
        for _ in 0..<100 {
            if model.tasks.count == 2 && model.loadError == nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.tasks.count == 2)
        #expect(model.loadError == nil)
        #expect(model.weights.count == 1)
    }

    @Test func openConfiguresBusyTimeout() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "care-busy-\(UUID()).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        let db = try CareDatabase.open(at: url)
        let timeout = try db.writer.read { try Int.fetchOne($0, sql: "PRAGMA busy_timeout") }
        #expect(timeout == 5000)
    }
}
