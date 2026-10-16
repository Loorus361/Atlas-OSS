import Foundation
import Testing
@testable import AtlasCareLogic

struct CareTaskEditingTests {
    @Test func staleTaskEditorCannotUndoPauseOrOverwriteHistory() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("atlas-care-edit-\(UUID())/care.sqlite")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = CareStore(try CareDatabase.open(at: url))
        let task = CareTask(title: "Testaufgabe", schedule: .interval(count: 1, unit: .day), startDay: "2026-10-01")
        try store.saveTask(task)
        let completion = try store.complete(task.id)
        try store.setPaused(task.id, paused: true)
        var edited = task; edited.title = "Geändert"
        #expect(throws: (any Error).self) { try store.saveTask(edited, expected: task) }
        let current = try #require(try store.snapshot().tasks.first)
        #expect(current.pausedAt != nil && current.title == task.title)
        #expect(try store.snapshot().completions.first?.id == completion)
    }

    @Test(arguments: ["changed", "deleted", "added"]) func staleTargetEditorPreservesNewerTargets(_ change: String) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("atlas-target-edit-\(UUID())/care.sqlite")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = CareStore(try CareDatabase.open(at: url))
        let id = try store.setTarget(kg: 20, validFrom: "2026-10-01", expected: [])
        let expected = try store.snapshot().targets
        switch change {
        case "changed": _ = try store.setTarget(kg: 21, validFrom: "2026-10-01", expected: expected)
        case "deleted": try store.deleteTarget(id)
        default: _ = try store.setTarget(kg: 19, validFrom: "2026-10-02")
        }
        let current = try store.snapshot().targets
        do {
            _ = try store.setTarget(kg: 18, validFrom: "2026-10-01", expected: expected)
            Issue.record("Veralteter Zielbestand wurde akzeptiert")
        } catch {
            #expect(error.localizedDescription == "Das Ziel wurde inzwischen geändert. Bitte neu öffnen.")
        }
        #expect(try store.snapshot().targets == current)
    }
}
