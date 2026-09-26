import Foundation
import Testing
@testable import AtlasLogic

@MainActor
struct FeedingPersistenceTests {
    let instant = DayKey.instant("2026-09-22T10:00:00Z")!
    let food = FoodComponent(id: "dry", name: "Synthetic dry", kind: "dry", kcalPer100g: 350, calorieShare: 1)
    func location() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("atlas-check-\(UUID())/feeding.json") }
    /// Dieselben Abläufe gegen die bisherige JSON-Datei und die neue Rosie-Datenbank.
    func makeRepository(_ kind: String) -> any FeedingRepository {
        kind == "sqlite" ? SQLiteFeedingRepository(url: location().deletingPathExtension().appendingPathExtension("sqlite"))
                         : FileFeedingRepository(url: location())
    }
    func configured(_ repository: any FeedingRepository) -> FeedingWorkspace {
        let state = FeedingWorkspace(repository: repository, now: { instant })
        state.load()
        #expect(state.savePlan(FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 700, mealCount: 2, foods: [food])))
        return state
    }
    @Test(arguments: ["json", "sqlite"]) func restartCorrectionBackupAndIndependentMedication(_ kind: String) throws {
        let repository = makeRepository(kind)
        let state = configured(repository)
        let schedule = MedicationSchedule(medicationID: "synthetic", name: "Example only", amount: "1/2", unit: "unit", slot: .morning, startDate: state.today)
        #expect(state.addSchedule(schedule))
        let id = try #require(state.day?.nextMeal?.id)
        state.day?.edit(foodID: "dry", text: "37,51234567")
        state.feed(id); state.feed(id)
        let fedID = try #require(state.day?.completed.first?.id)
        #expect(state.day?.completed.count == 1)
        #expect(state.document.administrations.isEmpty)
        #expect(state.day?.completed.first?.portions.first?.grams == 37.51234567)
        state.give(schedule); state.give(schedule)
        #expect(state.document.administrations.count == 1)
        let reloaded = FeedingWorkspace(repository: repository, now: { instant })
        reloaded.load()
        let saved = try #require(reloaded.day?.completed.first)
        #expect(saved.id == fedID)
        #expect(saved.portions.first?.grams == 37.51234567)
        #expect(reloaded.administration(for: schedule)?.givenAt == instant)
        #expect(reloaded.correct(saved, grams: ["dry": "40"], time: instant.addingTimeInterval(-60)))
        #expect(reloaded.day?.completed.first?.id == saved.id)
        #expect(reloaded.document.administrations.count == 1)
        let restored = FeedingWorkspace(repository: makeRepository(kind), now: { instant })
        restored.load()
        #expect(restored.restore(try reloaded.backup()))
        #expect(restored.day?.completed.first?.portions.first?.grams == 40)
        #expect(restored.document.administrations.first?.id == reloaded.document.administrations.first?.id)
        #expect(!restored.restore(try reloaded.backup()))
        restored.undoDose(try #require(restored.document.administrations.first))
        #expect(restored.document.administrations.first?.voidedAt != nil)
        #expect(restored.day?.completed.first?.portions.first?.grams == 40)
    }
    @Test func failedWriteDoesNotConsumeMealAndCorruptionDoesNotReset() throws {
        let good = FileFeedingRepository(url: location())
        _ = configured(good)
        let failing = FeedingWorkspace(repository: RejectWrites(document: try #require(try good.load())), now: { instant })
        failing.load()
        let id = try #require(failing.day?.nextMeal?.id)
        failing.feed(id)
        #expect(failing.day?.completed.isEmpty == true)
        #expect(failing.day?.nextMeal?.id == id)
        #expect(failing.error != nil)
        let invalid = Data("{damaged".utf8)
        try invalid.write(to: good.url)
        let corrupt = FeedingWorkspace(repository: good, now: { instant })
        corrupt.load()
        #expect(!corrupt.writable)
        #expect(try Data(contentsOf: good.url) == invalid)
    }
    @Test func malformedImportAndUnknownFieldsAreNeverSilentlyDiscarded() throws {
        let repo = FileFeedingRepository(url: location())
        let state = FeedingWorkspace(repository: repo, now: { instant }); state.load()
        #expect(!state.importArchive(Data("{}".utf8)))
        #expect(state.document.sourceArchive == nil)
        var root = try #require(JSONSerialization.jsonObject(with: state.backup()) as? [String: Any])
        root["futureExtension"] = ["keep": true]
        #expect(throws: (any Error).self) { try FileFeedingRepository.decode(JSONSerialization.data(withJSONObject: root)) }
    }
    @Test func realExportRoundTripWhenProvided() throws {
        guard let path = ProcessInfo.processInfo.environment["ATLAS_IMPORT_FIXTURE"] else { return }
        let bytes = try Data(contentsOf: URL(fileURLWithPath: path))
        let source = try WebFeedingArchive(data: bytes)
        let state = FeedingWorkspace(repository: FileFeedingRepository(url: location()), now: { instant }); state.load()
        #expect(state.importArchive(bytes))
        #expect(state.day != nil)
        #expect(state.dayIssue == nil)
        #expect(!state.importArchive(bytes))
        let restored = try FileFeedingRepository.decode(state.backup())
        #expect(restored.sourceArchive == bytes)
        let archive = try WebFeedingArchive(data: #require(restored.sourceArchive))
        #expect(archive.days == source.days)
        #expect(archive.days.flatMap { archive.doses(on: $0) }.map(\.givenAt) == source.days.flatMap { source.doses(on: $0) }.map(\.givenAt))
        // Unknown source fields are preserved as exact source bytes.
        var root = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        root["futureExtension"] = ["keep": [1, 2, 3]]
        let extended = try JSONSerialization.data(withJSONObject: root)
        var document = restored; document.sourceArchive = extended
        #expect(try FileFeedingRepository.decode(FileFeedingRepository.encode(document)).sourceArchive == extended)
    }
}

private struct RejectWrites: FeedingRepository {
    let document: FeedingDocument
    func load() throws -> FeedingDocument? { document }
    func save(_ document: FeedingDocument) throws { throw FeedingFailure.invalid("Simulated full disk") }
}
