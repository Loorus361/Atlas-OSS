import Foundation
import Testing
@testable import AtlasLogic

@MainActor struct CalendarMedicationTests {
    @Test func calendarHandlesLeapYearDSTAndBounds() throws {
        let february = CalendarMonth(containing: DayKey.date("2024-02-15")!)
        #expect(february.days.filter(february.contains).count == 29)
        #expect(DayKey.calendar.component(.weekday, from: february.days[0]) == 2)
        #expect(DayKey.string(february.shifted(-2).start) == "2023-12-01")
        let march = CalendarMonth(containing: DayKey.date("2026-03-20")!)
        #expect(Set(march.days.map(DayKey.string)).count == 42)
        #expect(march.days.filter(march.contains).count == 31)
        let upper = DayKey.date("2026-03-23")!
        #expect(!march.shifted(1).intersects(lower: nil, upper: upper))
        #expect(CalendarMonth.allows(upper, lower: upper, upper: upper))
        #expect(!CalendarMonth.allows(DayKey.date("2026-03-24")!, lower: nil, upper: upper))
    }

    /// Grenzen aus Issue #10 in Berliner Ortszeit (Sommer- und Winterzeit).
    @Test func medicationSlotsBecomeDueAtTheirTime() throws {
        func at(_ iso: String) -> Date { DayKey.instant(iso)! }
        #expect(MedicationSlot.morning.isDue(at: at("2026-09-27T22:00:00Z")))    // 00:00 Berlin
        #expect(!MedicationSlot.noon.isDue(at: at("2026-09-27T08:29:00Z")))      // 10:29
        #expect(MedicationSlot.noon.isDue(at: at("2026-09-27T08:30:00Z")))       // 10:30
        #expect(!MedicationSlot.afternoon.isDue(at: at("2026-09-27T11:29:00Z"))) // 13:29
        #expect(MedicationSlot.afternoon.isDue(at: at("2026-09-27T11:30:00Z")))  // 13:30
        #expect(!MedicationSlot.evening.isDue(at: at("2026-12-01T16:29:00Z")))   // 17:29 Winterzeit
        #expect(MedicationSlot.evening.isDue(at: at("2026-12-01T16:30:00Z")))    // 17:30 Winterzeit
        #expect(MedicationSlot.night.dueMinute == MedicationSlot.evening.dueMinute)
        #expect(MedicationSlot.afternoon.dueTime == "13:30")
        let morning = at("2026-09-27T06:00:00Z")                                 // 08:00
        #expect(MedicationSlot.nextUpcoming(among: [.evening, .afternoon, .morning], at: morning) == .afternoon)
        #expect(MedicationSlot.nextUpcoming(among: [.morning], at: morning) == nil)
    }

    @Test func deleteUnusedMedicationPreservesOthersAndRejectsHistory() throws {
        let repository = FileFeedingRepository(url: FileManager.default.temporaryDirectory.appendingPathComponent("atlas-delete-\(UUID())/feeding.json"))
        let instant = DayKey.instant("2026-09-23T08:00:00Z")!
        let state = FeedingWorkspace(repository: repository, now: { instant }); state.load()
        let unused = MedicationSchedule(medicationID: "unused", name: "Test", amount: "1", unit: "Löffel", slot: .afternoon, startDate: state.today)
        let second = MedicationSchedule(medicationID: "unused", name: "Test", amount: "1", unit: "Löffel", slot: .evening, startDate: state.today)
        let used = MedicationSchedule(medicationID: "used", name: "Erhalten", amount: "1", unit: "Tablette", slot: .morning, startDate: state.today)
        #expect(state.addSchedule(unused)); #expect(state.addSchedule(second)); #expect(state.addSchedule(used))
        state.give(used)
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        let before = try encoder.encode(state.document.administrations)
        #expect(state.canDeleteMedication("unused"))
        #expect(state.deleteMedication("unused"))
        #expect(try encoder.encode(state.document.administrations) == before)
        #expect(!state.deleteMedication("used"))
        state.undoDose(try #require(state.document.administrations.first))
        #expect(!state.canDeleteMedication("used"))
        let saved = try repository.load()
        let loaded = try #require(saved)
        #expect(loaded.schedules.map(\.id) == [used.id])
        #expect(loaded.administrations.count == 1)
        #expect(state.medicationChoices.allSatisfy { $0.id != "unused" })
        #expect(MedicationSlot.selectable.map(\.rawValue) == ["Morgens", "Mittags", "Nachmittags", "Abends"])
        #expect(try JSONDecoder().decode(MedicationSlot.self, from: Data("\"Zur Nacht\"".utf8)) == .night)
    }
}
