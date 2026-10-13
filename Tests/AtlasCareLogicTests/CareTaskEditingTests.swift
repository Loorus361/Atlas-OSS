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
}
