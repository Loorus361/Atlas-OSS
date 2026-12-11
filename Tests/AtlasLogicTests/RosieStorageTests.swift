import Foundation
import GRDB
import Testing
@testable import AtlasLogic

/// Risiken des Datenbankspeichers, die es mit der JSON-Datei nicht gab: Abgleichsvermerke,
/// veralteter Stand im Arbeitsspeicher und Einträge, die von einem anderen Gerät stammen.
@MainActor struct RosieStorageTests {
    let instant = DayKey.instant("2026-09-22T10:00:00Z")!
    let food = FoodComponent(id: "dry", name: "Trocken", kind: "dry", kcalPer100g: 350, calorieShare: 1)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("rosie-check-\(UUID()).sqlite")

    func workspace() -> FeedingWorkspace {
        let state = FeedingWorkspace(repository: SQLiteFeedingRepository(url: url), now: { instant })
        state.load()
        return state
    }
    func raw() throws -> any DatabaseWriter { try DatabaseQueue(path: url.path) }
    func count(_ sql: String) throws -> Int { try raw().read { try Int.fetchOne($0, sql: sql)! } }

    @Test func onlyRealChangesAreMarkedForUploadAndRemovalLeavesTombstone() throws {
        let state = workspace()
        #expect(state.savePlan(FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 700, mealCount: 2, foods: [food])))
        state.feed(try #require(state.day?.nextMeal?.id))
        let meal = try #require(state.day?.completed.first)
        try raw().write { try $0.execute(sql: "UPDATE feeding_meal SET pending = 0; UPDATE feeding_plan SET pending = 0") }

        let reloaded = workspace()
        reloaded.feed(try #require(reloaded.day?.nextMeal?.id))  // ändert nur die zweite Mahlzeit
        #expect(try count("SELECT COUNT(*) FROM feeding_meal WHERE pending = 1") == 1)
        #expect(try count("SELECT COUNT(*) FROM feeding_plan WHERE pending = 1") == 0)

        #expect(reloaded.removeMeal(try #require(reloaded.day?.completed.first { $0.id == meal.id })))
        #expect(try count("SELECT COUNT(*) FROM feeding_meal WHERE deleted_at IS NOT NULL AND pending = 1") == 1)
        let again = workspace()
        #expect(again.day?.open.map(\.name) == ["Mahlzeit 1"])
        #expect(again.day?.completed.count == 1)
    }

    /// Ein beim Öffnen gelesener Planbestand, den ein Abgleich inzwischen geändert hat (hier: Wasser nachgeladen),
    /// wird nicht überschrieben.
    @Test func stalePlanFormIsRejected() throws {
        let state = workspace()
        #expect(state.savePlan(FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 700, mealCount: 2, foods: [food])))
        let opened = state.planBaseline()
        // Noch ohne Neuladen des Arbeitsstands (Abgleich läuft): die Prüfung liest die Datenbank.
        try raw().write { try $0.execute(sql: "UPDATE feeding_plan SET water_grams = 100") }
        let edited = FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 650, mealCount: 2, foods: [food])
        #expect(!state.savePlan(edited, expectedPlans: opened))
        #expect(try count("SELECT COUNT(*) FROM feeding_plan WHERE water_grams = 100") == 1)
        state.clearError()
        #expect(state.savePlan(edited, expectedPlans: state.planBaseline()))
        #expect(state.currentPlan?.targetKcal == 650)
    }

    /// Planformular während eines Abgleichs: Der Arbeitsstand zeigt noch Plan A von gestern, gespeichert ist schon
    /// Plan B ab heute mit Wasser. Bearbeitet wird B, nicht A; ein entfallener künftiger Plan wird abgewiesen.
    @Test func planFormStartsFromStoredPlan() throws {
        let store = RosieStore(try RosieDatabase.open(at: url))
        try store.writer.write { try RosieStore.upsert(try StoredPlanRow(FeedingPlan(effectiveDate: "2026-09-21", targetKcal: 700,
                                                                                         mealCount: 2, foods: [food])), now: instant, in: $0) }
        let state = workspace()
        let shown = try #require(state.currentPlan)
        try store.writer.write { try RosieStore.upsert(try StoredPlanRow(FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 650, mealCount: 2,
                                                                                         foods: [food], waterGrams: 100)), now: instant, in: $0) }
        let baseline = state.planBaseline()
        let start = try state.planForEditing(shown, baseline: baseline)
        #expect(start?.effectiveDate == "2026-09-22" && start?.waterGrams == 100)
        #expect(try state.planForEditing(nil, baseline: baseline)?.waterGrams == 100)
        #expect(throws: FeedingFailure.self) {
            try state.planForEditing(FeedingPlan(effectiveDate: "2026-09-30", targetKcal: 700, mealCount: 2, foods: [food]), baseline: baseline)
        }
    }

    @Test func staleWorkspaceDoesNotOverwriteNewerEntriesFromElsewhere() throws {
        let stale = workspace()
        #expect(stale.savePlan(FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 700, mealCount: 2, foods: [food])))
        stale.feed(try #require(stale.day?.nextMeal?.id))
        let meal = try #require(stale.day?.completed.first)

        // Anderes Gerät korrigiert dieselbe Fütterung (später per Abgleich angekommen).
        let other = workspace()
        #expect(other.correct(try #require(other.day?.completed.first), grams: ["dry": "99"], time: instant))

        // Der veraltete Stand speichert eine andere Änderung; die Korrektur bleibt erhalten.
        stale.feed(try #require(stale.day?.nextMeal?.id))
        let fresh = workspace()
        #expect(fresh.day?.completed.first { $0.id == meal.id }?.portions.first?.grams == 99)
        #expect(fresh.day?.completed.count == 2)
    }

    @Test func replacingTodaysPlanTwiceKeepsOnePlanRecord() throws {
        let state = workspace()
        for target in [700.0, 750, 800] {
            #expect(state.savePlan(FeedingPlan(effectiveDate: "2026-09-22", targetKcal: target, mealCount: 2, foods: [food])))
        }
        #expect(try count("SELECT COUNT(*) FROM feeding_plan WHERE deleted_at IS NULL") == 1)
        #expect(try count("SELECT COUNT(*) FROM feeding_plan") == 1)
        #expect(workspace().day?.targetKcal == 800)
    }

    @Test func syncedDuplicateDoseAndUnknownFormatDoNotBlockOrGetOverwritten() throws {
        let state = workspace()
        let schedule = MedicationSchedule(medicationID: "m", name: "Beispiel", amount: "1", unit: "Stück", slot: .morning, startDate: "2026-09-22")
        #expect(state.addSchedule(schedule))
        state.give(schedule)
        let dose = try #require(state.document.administrations.first)
        let second = MedicationAdministration(scheduleID: schedule.id, day: dose.day, name: dose.name, amount: dose.amount,
                                              unit: dose.unit, slot: dose.slot, givenAt: dose.givenAt)
        try raw().write { db in
            var row = StoredDoseRow(second); row.pending = false
            try row.insert(db)
            var future = StoredDoseRow(MedicationAdministration(scheduleID: nil, day: dose.day, name: "Neu", amount: "1", unit: "x",
                                                                    slot: nil, givenAt: dose.givenAt, medicationID: "neu"))
            future.format = RosieFormat.current + 1
            try future.insert(db)
        }
        let reloaded = workspace()
        #expect(reloaded.error == nil)
        #expect(reloaded.document.administrations.count == 2)
        #expect(DuplicateCheck.doses(reloaded.document.administrations) == [dose.id, second.id])
        #expect(try count("SELECT COUNT(*) FROM medication_dose WHERE format > 1") == 1)
    }

    // Review Astra 26.09., Befund 1: Gabe zu einer anderswo gelöschten Einnahmezeit.
    @Test func doseForScheduleDeletedElsewhereKeepsDataUsable() throws {
        let state = workspace()
        #expect(state.savePlan(FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 700, mealCount: 2, foods: [food])))
        let schedule = MedicationSchedule(medicationID: "m", name: "Beispiel", amount: "1", unit: "Stück", slot: .morning, startDate: "2026-09-22")
        #expect(state.addSchedule(schedule))
        state.give(schedule)
        try raw().write { try $0.execute(sql: "UPDATE medication_schedule SET deleted_at = 1, pending = 0") }
        let reloaded = workspace()
        #expect(reloaded.error == nil)
        #expect(reloaded.day?.targetKcal == 700)
        #expect(reloaded.document.administrations.count == 1)
        #expect(try reloaded.backup().isEmpty == false)
    }

    // Befund 4: Entfernen eines Doppeleintrags darf die Mahlzeit nicht wieder öffnen.
    @Test func removingDuplicateKeepsMealDone() throws {
        let state = workspace()
        #expect(state.savePlan(FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 700, mealCount: 1, foods: [food])))
        state.feed(try #require(state.day?.nextMeal?.id))
        let first = try #require(state.day?.completed.first)
        let twin = MealEntry(id: UUID(), day: "2026-09-22", number: 1, recordedAt: instant, portions: first.portions)
        try raw().write { db in var row = try StoredMealRow(twin); row.pending = false; try row.insert(db) }
        let reloaded = workspace()
        #expect(reloaded.day?.completed.count == 2)
        #expect(reloaded.removeMeal(try #require(reloaded.day?.completed.first { $0.id == twin.id })))
        #expect(reloaded.day?.open.isEmpty == true)
        #expect(workspace().day?.open.isEmpty == true)
    }

    // Befund 5: Heute angelegte, mit zurückgenommener Gabe erneut ab heute bearbeitete Einnahmezeit
    // darf keinen leeren Zeitraum (Ende = Beginn) erzeugen, den der Server ablehnt.
    @Test func editingScheduleSameDayCreatesNoEmptyRange() throws {
        let state = workspace()
        let schedule = MedicationSchedule(medicationID: "m", name: "Beispiel", amount: "1", unit: "Stück", slot: .morning, startDate: "2026-09-22")
        #expect(state.addSchedule(schedule))
        state.give(schedule)
        state.undoDose(try #require(state.document.administrations.first))
        var changed = schedule; changed.amount = "2"
        #expect(state.editSchedule(schedule, replacement: changed))
        #expect(state.document.schedules.allSatisfy { $0.endDate == nil || $0.endDate! > $0.startDate })
        #expect(try count("SELECT COUNT(*) FROM medication_schedule WHERE end_date IS NOT NULL AND end_date <= start_date") == 0)
    }

    // Befund 6: Sicherung enthält auch einen zweiten Plan desselben Datums (z. B. von zwei Geräten).
    @Test func backupContainsEveryPlan() throws {
        let state = workspace()
        #expect(state.savePlan(FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 700, mealCount: 2, foods: [food])))
        let other = FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 900, mealCount: 2, foods: [food])
        try raw().write { db in var row = try StoredPlanRow(other); row.pending = false; try row.insert(db) }
        let reloaded = workspace()
        #expect(reloaded.document.plans.count == 1)
        let backup = try FileFeedingRepository.decode(try reloaded.backup(), fromSync: true)
        #expect(backup.plans.count == 2)
    }

    // Nachprüfung Astra: Sicherung aus einem veralteten Arbeitsstand darf keine Löschung auslösen.
    @Test func backupFromStaleWorkspaceKeepsSyncedEntries() throws {
        let state = workspace()
        #expect(state.savePlan(FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 700, mealCount: 3, foods: [food])))
        // Abgleich hat eine Fütterung eines anderen Geräts gespeichert; die Oberfläche hat noch nicht neu geladen.
        let synced = MealEntry(id: UUID(), day: "2026-09-22", number: 1, recordedAt: instant,
                               portions: [FoodPortion(food: food, grams: 50)])
        try raw().write { db in var row = try StoredMealRow(synced); row.pending = false; try row.insert(db) }
        _ = try state.backup()
        state.feed(try #require(state.day?.nextMeal?.id))  // unabhängige Änderung aus dem alten Stand
        #expect(try count("SELECT COUNT(*) FROM feeding_meal WHERE id = '\(synced.id.uuidString.lowercased())' AND deleted_at IS NULL AND pending = 0") == 1)
    }

    @Test func openConfiguresBusyTimeout() throws {
        let db = try RosieDatabase.open(at: url)
        let timeout = try db.writer.read { try Int.fetchOne($0, sql: "PRAGMA busy_timeout") }
        #expect(timeout == 5000)
    }
}
