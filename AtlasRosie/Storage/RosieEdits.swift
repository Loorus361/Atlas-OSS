import Foundation
import GRDB

/// Einzelne Erfassungen direkt auf den Datensätzen (iPhone). Jede Aktion prüft ihre Fachregeln selbst,
/// schreibt über `upsert`/`delete` und wird damit wie jede lokale Änderung abgeglichen.
/// Futterpläne werden über `RosiePlanEdits` geändert. Einnahmezeiten (Issue #84)
/// folgen denselben Regeln wie am Mac (`MedicationScheduleRules`).
extension RosieStore {
    /// Laufender Stand für die Oberfläche; meldet sich bei jeder lokalen oder abgeglichenen Änderung neu.
    func observeContent() -> AsyncValueObservation<RosieContent> {
        ValueObservation.tracking { db in try Self.content(db) }.values(in: writer)
    }

    /// Neue Fütterung mit eigener ID (so bleiben Erfassungen derselben Mahlzeit auf zwei Geräten unterscheidbar).
    /// `number` ist die geplante Mahlzeit, `nil` eine zusätzliche Fütterung. Ist dieselbe Mahlzeit lokal schon
    /// erfasst (z. B. inzwischen vom Mac übernommen, während das Blatt offen war), wird nichts geschrieben.
    /// Offline auf zwei Geräten entstandene Doppeleinträge bleiben möglich und werden markiert.
    @discardableResult
    func recordMeal(day: String, number: Int?, at time: Date, portions: [FoodPortion], water: Double? = nil,
                    now: Date = .now, expectedDraft: FeedingDraft? = nil) throws -> MealEntry {
        try Self.checkMeal(day: day, at: time, portions: portions, water: water, now: now)
        let entry = MealEntry(id: UUID(), day: day, number: number, recordedAt: time, portions: portions, waterGrams: water)
        try writer.write { db in
            if let expectedDraft {
                let content = try Self.content(db)
                guard !content.hasUnreadableMeals,
                      let snapshot = FeedingDayDerivation.snapshot(on: day, plans: content.plans, meals: content.mealsWithReservations),
                      expectedDraft.matches(day: day, snapshot: snapshot, additional: true) else {
                    throw FeedingFailure.invalid("Der Fütterungsstand hat sich geändert. Bitte die Fütterung neu öffnen.")
                }
            }
            try Self.checkReservation(day: day, number: number, in: db)
            try Self.upsert(try StoredMealRow(entry), now: now, in: db)
            try Self.setMeta(Self.feedingDraftKey, nil, in: db)
        }
        return entry
    }

    /// Korrigiert Mengen, Wasser, Uhrzeit und Futtertag. Futtersorten und damalige Energiedichten bleiben unverändert.
    /// `water`: gegebenes Wasser nach der Korrektur (`nil` = keines). Ist es gegenüber `meal` (Stand beim Öffnen)
    /// unverändert, bleibt das inzwischen gespeicherte Wasser (z. B. vom Abgleich nachgeladen).
    /// Ein anderer Futtertag (`day`) gibt die Mahlzeit am bisherigen Tag frei und belegt am Zieltag die erste
    /// offene geplante Mahlzeit; ist dort keine mehr offen, zählt sie als zusätzliche Fütterung (Issue #61).
    func correctMeal(_ meal: MealEntry, day: String? = nil, at time: Date, grams: [Double], water: Double?, now: Date = .now) throws {
        guard grams.count == meal.portions.count else { throw FeedingFailure.invalid("Mengen passen nicht zur Fütterung.") }
        let portions = zip(meal.portions, grams).map { FoodPortion(food: $0.food, grams: $1) }
        let target = day ?? meal.day
        try Self.checkMeal(day: target, at: time, portions: portions, water: water, now: now)
        try writer.write { db in
            guard let stored = try StoredMealRow.fetchOne(db, key: Self.key(meal.id)), stored.deleted_at == nil else {
                throw FeedingFailure.invalid("Diese Fütterung wurde inzwischen entfernt.")
            }
            let water = water == meal.waterGrams ? stored.water_grams : water
            let number = target == meal.day ? meal.number : try Self.firstOpenMeal(on: target, excluding: meal.id, in: db)
            let updated = MealEntry(id: meal.id, day: target, number: number, recordedAt: time, portions: portions, waterGrams: water)
            try Self.upsert(try StoredMealRow(updated), now: now, in: db)
        }
    }

    /// Erste geplante Mahlzeitnummer des Tages, die weder erfasst noch vorgemerkt ist; `nil` ohne Plan oder wenn alle belegt sind.
    private static func firstOpenMeal(on day: String, excluding id: UUID, in db: Database) throws -> Int? {
        let content = try content(db)
        guard let plan = FeedingDayDerivation.plan(on: day, from: content.plans) else { return nil }
        // Direkt aus den gespeicherten Zeilen, damit auch Fütterungen in neuerem Format ihre Nummer belegen.
        let stored = try Int.fetchAll(db, sql: "SELECT meal_number FROM feeding_meal WHERE day = ? AND deleted_at IS NULL AND meal_number IS NOT NULL AND id != ?",
                                      arguments: [day, key(id)])
        let reserved = content.scheduledFeedings.filter { $0.day == day && $0.id != id }.compactMap(\.number)
        let taken = Set(stored + reserved)
        return (1...plan.mealCount).first { !taken.contains($0) }
    }

    /// Entfernt eine Fütterung (Löschvermerk). Ohne weiteren Eintrag ist die Mahlzeit danach wieder offen.
    func removeMeal(_ id: UUID, now: Date = .now) throws {
        try writer.write { db in try Self.delete(StoredMealRow.self, id: Self.key(id), now: now, in: db) }
    }

    /// Hakt eine Einnahmezeit für einen Tag ab. Eine bereits gültige Gabe wird nicht verdoppelt.
    @discardableResult
    func giveDose(_ schedule: MedicationSchedule, day: String, at time: Date, now: Date = .now) throws -> MedicationAdministration {
        guard DayKey.string(time) == day, time <= now, schedule.applies(to: day) else {
            throw FeedingFailure.invalid("Diese Einnahmezeit gilt an diesem Tag nicht.")
        }
        let dose = MedicationAdministration(scheduleID: schedule.id, day: day, name: schedule.name, amount: schedule.amount,
                                            unit: schedule.unit, slot: schedule.slot, givenAt: time, medicationID: schedule.medicationID)
        try writer.write { db in
            let given = try StoredDoseRow.filter(sql: "deleted_at IS NULL AND voided_at IS NULL AND day = ? AND schedule_id = ?",
                                                 arguments: [day, Self.key(schedule.id)]).fetchCount(db)
            guard given == 0 else { throw FeedingFailure.invalid("Diese Gabe ist bereits erfasst.") }
            try Self.upsert(StoredDoseRow(dose), now: now, in: db)
        }
        return dose
    }

    /// Nimmt eine Gabe zurück. Sie bleibt mit Rücknahmezeitpunkt erhalten (wie am Mac).
    func voidDose(_ id: UUID, now: Date = .now) throws {
        try writer.write { db in
            guard let row = try StoredDoseRow.fetchOne(db, key: Self.key(id)), row.deleted_at == nil else { return }
            var dose = try row.dose()
            guard dose.voidedAt == nil else { return }
            dose.voidedAt = now
            try Self.upsert(StoredDoseRow(dose), now: now, in: db)
        }
    }

    /// Korrigiert Uhrzeit, Menge und Einheit einer Gabe wie am Mac: Das Original bleibt zurückgenommen erhalten,
    /// die korrigierte Gabe entsteht neu (gleiche Einnahmezeit bzw. Einzelgabe, gleicher Tag). Unverändert: nichts.
    @discardableResult
    func correctDose(_ dose: MedicationAdministration, amount: String, unit: String, at time: Date,
                     now: Date = .now) throws -> MedicationAdministration? {
        let amount = amount.trimmingCharacters(in: .whitespacesAndNewlines)
        let unit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard DayKey.string(time) == dose.day, time <= now else {
            throw FeedingFailure.invalid("Die Uhrzeit muss am Tag der Gabe und nicht in der Zukunft liegen.")
        }
        guard !amount.isEmpty, !unit.isEmpty else { throw FeedingFailure.invalid("Menge und Einheit angeben.") }
        return try writer.write { db in
            guard let row = try StoredDoseRow.fetchOne(db, key: Self.key(dose.id)), row.deleted_at == nil,
                  var original = try? row.dose(), original.voidedAt == nil else {
                throw FeedingFailure.invalid("Diese Gabe wurde inzwischen zurückgenommen oder geändert.")
            }
            guard original.amount != amount || original.unit != unit || original.givenAt != time else { return nil }
            original.voidedAt = now
            let corrected = MedicationAdministration(scheduleID: original.scheduleID, day: original.day, name: original.name,
                                                     amount: amount, unit: unit, slot: original.slot, givenAt: time,
                                                     medicationID: original.medicationID)
            try Self.upsert(StoredDoseRow(original), now: now, in: db)
            try Self.upsert(StoredDoseRow(corrected), now: now, in: db)
            return corrected
        }
    }

    // MARK: Einnahmezeiten

    func addSchedule(_ schedule: MedicationSchedule, now: Date = .now) throws {
        try saveSchedule(schedule, replacing: nil, now: now)
    }

    func editSchedule(_ original: MedicationSchedule, to replacement: MedicationSchedule, now: Date = .now) throws {
        try saveSchedule(replacement, replacing: original, now: now)
    }

    struct DoseChange {
        let start: String
        let amount: String
        let unit: String
    }

    /// Beide Abschnitte gemeinsam prüfen und speichern. Das Enddatum gehört zum letzten Abschnitt.
    func saveSchedule(_ schedule: MedicationSchedule, replacing original: MedicationSchedule?,
                      change: DoseChange? = nil, now: Date = .now) throws {
        try changeSchedules(now: now) { schedules, doses in
            let today = DayKey.string(now)
            var first = schedule
            if let change { first.endDate = change.start }
            let next: [MedicationSchedule]
            if let original {
                guard schedules.first(where: { $0.id == original.id }) == original else {
                    throw FeedingFailure.invalid("Diese Einnahmezeit wurde inzwischen geändert. Bitte neu öffnen.")
                }
                next = try MedicationScheduleRules.editing(original, to: first, in: schedules, doses: doses, today: today)
            } else {
                next = try MedicationScheduleRules.adding(first, to: schedules, today: today)
            }
            guard let change else { return next }
            var second = schedule
            second.id = UUID()
            second.startDate = change.start
            second.amount = change.amount
            second.unit = change.unit
            return try MedicationScheduleRules.adding(second, to: next, today: today)
        }
    }

    func stopSchedule(_ schedule: MedicationSchedule, now: Date = .now) throws {
        try changeSchedules(now: now) { schedules, _ in
            guard schedules.contains(schedule) else {
                throw FeedingFailure.invalid("Diese Einnahmezeit wurde inzwischen geändert oder entfernt.")
            }
            return MedicationScheduleRules.stopping(schedule, in: schedules, now: now)
        }
    }

    func deleteMedication(_ medicationID: String, now: Date = .now) throws {
        try changeSchedules(now: now) { schedules, doses in
            try MedicationScheduleRules.deleting(medicationID: medicationID, from: schedules, doses: doses)
        }
    }

    /// Wendet eine Regel auf den aktuellen gespeicherten Stand an und schreibt nur die Unterschiede.
    /// Gaben aller Formate zählen mit (auch nicht lesbare schützen vor Löschen), Einnahmezeiten neuerer Formate
    /// lehnt `upsert`/`delete` ab.
    private func changeSchedules(now: Date, _ change: ([MedicationSchedule], [MedicationAdministration]) throws -> [MedicationSchedule]) throws {
        try writer.write { db in
            let content = try Self.content(db)
            guard !content.hasUnreadableRecords else {
                throw FeedingFailure.invalid("Einige Rosie-Einträge stammen aus einer neueren Atlas-Version. Bitte zuerst aktualisieren.")
            }
            let old = Dictionary(uniqueKeysWithValues: content.schedules.map { ($0.id, $0) })
            let next = try change(content.schedules, content.doses)
            for schedule in next where old[schedule.id] != schedule {
                try Self.upsert(StoredScheduleRow(schedule), now: now, in: db)
            }
            for id in Set(old.keys).subtracting(next.map(\.id)) {
                try Self.delete(StoredScheduleRow.self, id: Self.key(id), now: now, in: db)
            }
        }
    }

    private static func checkMeal(day: String, at time: Date, portions: [FoodPortion], water: Double?, now: Date) throws {
        guard FeedingDayBoundary.allows(day: day, for: time), time <= now else {
            throw FeedingFailure.invalid("Die Uhrzeit muss am Futtertag oder dem Tag danach liegen und nicht in der Zukunft.")
        }
        guard !portions.isEmpty, portions.allSatisfy({ $0.grams.isFinite && (0...2000).contains($0.grams) }) else {
            throw FeedingFailure.invalid("Alle Mengen müssen zwischen 0 und 2.000 g liegen.")
        }
        guard portions.contains(where: { $0.grams > 0 }) else {
            throw FeedingFailure.invalid("Mindestens eine Menge muss größer als 0 sein.")
        }
        try checkWater(water)
    }

    static func checkWater(_ water: Double?) throws {
        guard water.map({ $0.isFinite && $0 > 0 && $0 <= 2000 }) ?? true else {
            throw FeedingFailure.invalid("Wasser von 0 bis 2.000 g angeben.")
        }
    }

    private static func key(_ id: UUID) -> String { id.uuidString.lowercased() }
}
