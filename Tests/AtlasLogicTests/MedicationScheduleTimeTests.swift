import Foundation
import GRDB
import Testing
@testable import AtlasLogic

/// Einnahmezeiten mit Uhrzeit (Issue #84): ältere Einträge behalten ihre Tageszeit, Fälligkeit folgt der Uhrzeit,
/// Änderungen deuten keine früheren Gaben um, iPhone und Mac nutzen dieselben Regeln.
struct MedicationScheduleTimeTests {
    let today = "2026-10-12"
    let now = DayKey.instant("2026-10-12T08:30:00Z")!  // 10:30 in Berlin

    func store() throws -> RosieStore {
        RosieStore(try RosieDatabase.open(at: FileManager.default.temporaryDirectory.appendingPathComponent("rosie-med-time-\(UUID()).sqlite")))
    }

    func timed(_ minute: Int, id: String = "enurace", start: String = "2026-10-01") -> MedicationSchedule {
        MedicationSchedule(medicationID: id, name: "Enurace", amount: "1/6", unit: "Tablette", dueMinute: minute, startDate: start)
    }

    @Test func dueFollowsTimeAndLegacyKeepsSlotBoundary() {
        let berlin = { (time: String) in DayKey.instant("2026-10-12T\(time):00+02:00")! }
        #expect(!timed(16 * 60).isDue(at: berlin("15:59")))
        #expect(timed(16 * 60).isDue(at: berlin("16:00")))
        #expect(timed(16 * 60).slot == .afternoon)
        let legacy = MedicationSchedule(medicationID: "x", name: "Alt", amount: "1", unit: "Tablette", slot: .afternoon, startDate: today)
        #expect(legacy.dueMinute == nil && legacy.timeLabel == "Nachmittags")
        #expect(!legacy.isDue(at: berlin("13:29")) && legacy.isDue(at: berlin("13:30")))
        #expect(MedicationSlot.containing(minute: 10 * 60 + 29) == .morning)
        #expect(MedicationSlot.containing(minute: 17 * 60 + 30) == .evening)
    }

    /// Bestehende Datenbank ohne Uhrzeit-Spalte: Die Einnahmezeit bleibt erhalten und liest sich unverändert als Tageszeit.
    @Test func migrationKeepsExistingScheduleWithoutTime() throws {
        let writer = try DatabaseQueue()
        _ = try RosieDatabase(writer: writer)
        try writer.write { db in
            try db.execute(sql: "ALTER TABLE medication_schedule DROP COLUMN due_minute; DELETE FROM grdb_migrations WHERE identifier = 'v4-medication-due-minute'")
            try db.execute(sql: """
                INSERT INTO medication_schedule (id, format, server_version, edited_at, pending, medication_id, name, amount, unit, slot, start_date)
                VALUES ('00000000-0000-0000-0000-000000000001', 1, 3, 1, 0, 'm', 'Alt', '1', 'Tablette', 'Nachmittags', '2026-09-27')
                """)
        }
        let store = RosieStore(try RosieDatabase(writer: writer))
        let schedule = try #require(store.content().schedules.first)
        #expect(schedule.slot == .afternoon && schedule.dueMinute == nil)
        let row = try #require(try writer.read { try StoredScheduleRow.fetchOne($0) })
        #expect(row.server_version == 3 && !row.pending)
    }

    @Test func sameTimeIsRejectedOtherTimeInSameSlotAllowed() throws {
        let existing = [timed(8 * 60)]
        #expect(throws: FeedingFailure.self) { try MedicationScheduleRules.adding(timed(8 * 60, start: today), to: existing, today: today) }
        let added = try MedicationScheduleRules.adding(timed(9 * 60, start: today), to: existing, today: today)
        #expect(added.count == 2)
        #expect(throws: FeedingFailure.self) { try MedicationScheduleRules.adding(timed(9 * 60, start: "2026-10-11"), to: existing, today: today) }
    }

    /// Heute schon gegeben: Änderung frühestens morgen; die alte Einnahmezeit endet, die Gabe bleibt bei ihr.
    @Test func changeAfterTodaysDoseStartsTomorrowAndKeepsHistory() throws {
        let store = try store()
        let original = timed(8 * 60)
        try store.writer.write { try RosieStore.upsert(StoredScheduleRow(original), now: now, in: $0) }
        let dose = try store.giveDose(original, day: today, at: now, now: now)

        var sameDay = timed(9 * 60, start: today); sameDay.id = UUID()
        #expect(throws: FeedingFailure.self) { try store.editSchedule(original, to: sameDay, now: now) }
        #expect(MedicationScheduleRules.earliestChange(of: original, doses: [dose], today: today) == "2026-10-13")

        let replacement = timed(9 * 60, start: "2026-10-13")
        try store.editSchedule(original, to: replacement, now: now)
        let schedules = try store.content().schedules.sorted { $0.startDate < $1.startDate }
        #expect(schedules.count == 2)
        #expect(schedules[0].id == original.id && schedules[0].endDate == "2026-10-13" && schedules[0].dueMinute == 8 * 60)
        #expect(schedules[1].dueMinute == 9 * 60 && schedules[1].endDate == nil)
        #expect(try store.content().doses.map(\.scheduleID) == [original.id])
        let pending = try store.writer.read { try StoredScheduleRow.filter(sql: "pending = 1").fetchCount($0) }
        #expect(pending == 2)
    }

    /// Einnahmezeit, die erst ab morgen gilt, ohne Gaben: Beenden entfernt sie (kein leerer Zeitraum für den Server).
    @Test func stoppingFutureScheduleRemovesIt() throws {
        let store = try store()
        let future = timed(8 * 60, start: "2026-10-13")
        let running = timed(15 * 60, id: "pain")
        try store.writer.write { db in
            try RosieStore.upsert(StoredScheduleRow(future), now: now, in: db)
            try RosieStore.upsert(StoredScheduleRow(running), now: now, in: db)
        }
        try store.stopSchedule(future, now: now)
        try store.stopSchedule(running, now: now)
        let content = try store.content()
        #expect(content.schedules.map(\.id) == [running.id])
        #expect(content.schedules[0].endDate == "2026-10-13")
    }

    /// Löschen nur ohne Gaben; auch eine zurückgenommene Gabe schützt.
    @Test func deleteIsBlockedByAnyDose() throws {
        let store = try store()
        let schedule = timed(8 * 60)
        try store.writer.write { try RosieStore.upsert(StoredScheduleRow(schedule), now: now, in: $0) }
        let dose = try store.giveDose(schedule, day: today, at: now, now: now)
        try store.voidDose(dose.id, now: now)
        #expect(throws: FeedingFailure.self) { try store.deleteMedication(schedule.medicationID, now: now) }
        let other = timed(8 * 60, id: "neu")
        try store.addSchedule(MedicationSchedule(medicationID: "neu", name: "Neu", amount: "1", unit: "Kapsel",
                                                 dueMinute: 12 * 60, startDate: today), now: now)
        try store.deleteMedication(other.medicationID, now: now)
        #expect(try store.content().schedules.map(\.medicationID) == ["enurace"])
    }

    /// Mac-Dokument (Sicherung) trägt die Uhrzeit mit und liest ältere Einträge ohne sie.
    @Test func documentRoundTripKeepsTime() throws {
        var document = FeedingDocument()
        document.schedules = [timed(16 * 60 + 15)]
        let data = try FileFeedingRepository.encode(document)
        #expect(try FileFeedingRepository.decode(data).schedules.first?.dueMinute == 16 * 60 + 15)
    }

    @Test func courseIncludesLastDayAndRejectsPartialChanges() throws {
        let db = try store()
        var plan = MedicationSchedule(medicationID: "test", name: "Test", amount: "2", unit: "mg",
                                      dueMinute: 600, startDate: "2026-12-16")
        plan.setLastDay(DayKey.date("2027-01-05"))
        try db.saveSchedule(plan, replacing: nil, change: .init(start: "2026-12-23", amount: "1,5", unit: "mg"), now: now)
        let rows = try db.content().schedules.sorted(by: MedicationSchedule.byTime)
        #expect(rows.filter { $0.applies(to: "2026-12-22") }.map(\.amount) == ["2"])
        #expect(rows.filter { $0.applies(to: "2026-12-23") }.map(\.amount) == ["1,5"])
        #expect(rows.filter { $0.applies(to: "2027-01-05") }.map(\.amount) == ["1,5"])
        #expect(!rows.contains { $0.applies(to: "2027-01-06") })
        let first = try #require(rows.first)
        var edit = first
        edit.id = UUID()
        edit.amount = "1/6"
        edit.unit = "Tablette à 50 mg"
        let change = RosieStore.DoseChange(start: "2026-12-23", amount: "1/2", unit: "Tablette à 10 mg")
        #expect(throws: FeedingFailure.self) { try db.saveSchedule(edit, replacing: first, change: change, now: now) }
        #expect(try db.content().schedules.sorted(by: MedicationSchedule.byTime) == rows)
        edit.setLastDay(nil)
        #expect(throws: FeedingFailure.self) { try db.saveSchedule(edit, replacing: first, change: change, now: now) }
        // Hinter der zweiten Phase wäre die neue Zeit frei, aber die erste würde die zweite überdecken.
        var late = edit
        late.startDate = "2027-01-06"
        #expect(throws: FeedingFailure.self) { try db.editSchedule(first, to: late, now: now) }
        #expect(try db.content().schedules.sorted(by: MedicationSchedule.byTime) == rows)
        edit.medicationID = "test2"
        try db.saveSchedule(edit, replacing: nil, change: change, now: now)
        let second = try #require(db.content().schedules.first { $0.medicationID == "test2" && $0.applies(to: change.start) })
        #expect(MedicationUnit.unitPhrase(for: "2", unit: second.unit) == "Tabletten à 10 mg")
        #expect(MedicationUnit.tabletStrength(second.unit) == "10")
        #expect(MedicationUnit.display(amount: second.amount, unit: second.unit) == "1/2 Tablette à 10 mg")
    }
}
