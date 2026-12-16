import Foundation
import GRDB

/// Aktueller lokaler Stand ohne Löschvermerke und ohne Datensätze in unbekannter Formatversion.
struct RosieContent: Sendable {
    var plans: [FeedingPlan] = []
    var meals: [MealEntry] = []
    var schedules: [MedicationSchedule] = []
    var doses: [MedicationAdministration] = []
    var scheduledFeedings: [ScheduledFeeding] = []
    /// Nur auf diesem Gerät gespeicherte Richtzeiten (`MealTargetTimeStore`); nicht Teil von `isEmpty`.
    var mealTargetTimes = MealTargetTimes()
    /// Nicht gelöschte Fütterungen in neuerer Formatversion sind vorhanden, aber hier nicht enthalten. Ableitungen
    /// wie „letzte Fütterung“ gelten dann als unbekannt statt als „keine“.
    var hasUnreadableMeals = false
    /// Pläne, Einnahmezeiten oder Gaben in neuerer Formatversion fehlen in diesem Stand. Auswertungen wie
    /// „ist noch etwas offen?“ (Erinnerungen) gelten dann als unbekannt.
    var hasUnreadableRecords = false
    func mealForMedication(_ schedule: MedicationSchedule, on day: String, excluding excluded: Set<String>) -> Int? {
        guard !excluded.contains(schedule.medicationID),
              let plan = FeedingDayDerivation.plan(on: day, from: plans) else { return nil }
        return mealTargetTimes.mealNumber(forDoseAt: schedule.effectiveDueMinute, count: plan.mealCount)
    }

    /// Eine frühe Fütterung holt offene Gaben aus „Später“. Vormerkungen zählen erst nach Ausführung.
    func mealRecorded(for schedule: MedicationSchedule, on day: String, excluding excluded: Set<String>) -> Bool {
        guard let number = mealForMedication(schedule, on: day, excluding: excluded) else { return false }
        return meals.contains { $0.day == day && $0.number == number }
    }

    var isEmpty: Bool { plans.isEmpty && meals.isEmpty && schedules.isEmpty && doses.isEmpty && scheduledFeedings.isEmpty }
}

/// Speicherzugriff für Fütterung und Medikamente. Jede lokale Änderung markiert den Datensatz als
/// „noch hochzuladen“ und setzt den Bearbeitungszeitpunkt (Grundlage für „zuletzt gespeichert gewinnt“).
/// Unveränderte Datensätze bleiben unberührt; Löschen ist immer ein Löschvermerk.
final class RosieStore: Sendable {
    let writer: any DatabaseWriter

    /// Eine gemeinsame Verbindung je App für Ansichten und Abgleich.
    static let shared: Result<RosieStore, any Error> = Result { RosieStore(try RosieDatabase.open(at: try RosieDatabase.defaultURL())) }

    init(_ database: RosieDatabase) { writer = database.writer }

    // MARK: Lesen

    func content() throws -> RosieContent {
        try writer.read(Self.content)
    }

    static func content(_ db: Database) throws -> RosieContent {
        RosieContent(plans: try visible(StoredPlanRow.self, db).map { try $0.plan() },
                     meals: try visible(StoredMealRow.self, db).map { try $0.entry() },
                     schedules: try visible(StoredScheduleRow.self, db).map { try $0.schedule() },
                     doses: try visible(StoredDoseRow.self, db).map { try $0.dose() },
                     scheduledFeedings: try scheduledFeedings(db),
                     mealTargetTimes: try mealTargetTimes(db),
                     hasUnreadableMeals: try StoredMealRow.filter(sql: "deleted_at IS NULL AND format > ?",
                                                                  arguments: [RosieFormat.current]).fetchCount(db) > 0,
                     hasUnreadableRecords: try unreadable(StoredPlanRow.self, db) || unreadable(StoredScheduleRow.self, db)
                        || unreadable(StoredDoseRow.self, db))
    }

    private static func unreadable<R: RosieRow>(_ type: R.Type, _ db: Database) throws -> Bool {
        try R.filter(sql: "deleted_at IS NULL AND format > ?", arguments: [RosieFormat.current]).fetchCount(db) > 0
    }

    /// Enthält die Datenbank überhaupt etwas (auch Gelöschtes oder unbekannte Formate)?
    func hasAnyData() throws -> Bool {
        try writer.read { db in
            try StoredPlanRow.fetchCount(db) + StoredMealRow.fetchCount(db) +
                StoredScheduleRow.fetchCount(db) + StoredDoseRow.fetchCount(db) +
                Int.fetchOne(db, sql: "SELECT COUNT(*) FROM local_meta")! +
                Int.fetchOne(db, sql: "SELECT COUNT(*) FROM scheduled_feeding")! > 0
        }
    }

    private static func visible<R: RosieRow>(_ type: R.Type, _ db: Database) throws -> [R] {
        try R.filter(sql: "deleted_at IS NULL AND format <= ?", arguments: [RosieFormat.current]).fetchAll(db)
    }

    // MARK: Lokale Bearbeitung (innerhalb von `writer.write`)

    /// Legt an oder übernimmt geänderten Inhalt. Ein gelöschter Datensatz derselben ID wird wiederbelebt.
    static func upsert<R: RosieRow>(_ row: R, now: Date, in db: Database) throws {
        // Eine hier gesetzte oder entfernte Wassermenge ist bewusst gewählt, nicht mehr „unbekannt“.
        if let water = row as? any RosieWaterRow,
           try water.water_grams != nil || (R.fetchOne(db, key: row.id) as? any RosieWaterRow)?.water_grams != nil {
            try markWaterKnown("\(R.databaseTableName)/\(row.id)", in: db)
        }
        guard let existing = try R.fetchOne(db, key: row.id) else {
            var fresh = row
            fresh.format = RosieFormat.current; fresh.server_version = 0
            fresh.edited_at = now.timeIntervalSince1970; fresh.deleted_at = nil; fresh.pending = true
            try fresh.insert(db)
            return
        }
        guard existing.format <= RosieFormat.current else {
            throw FeedingFailure.invalid("Ein Eintrag stammt aus einer neueren Atlas-Version und wird nicht überschrieben.")
        }
        var candidate = row
        candidate.format = existing.format; candidate.server_version = existing.server_version
        candidate.edited_at = existing.edited_at; candidate.deleted_at = nil; candidate.pending = existing.pending
        guard candidate != existing else { return }
        candidate.format = RosieFormat.current
        candidate.edited_at = now.timeIntervalSince1970
        candidate.pending = true
        try candidate.update(db)
    }

    /// Setzt einen Löschvermerk (bleibt erhalten, damit kein anderes Gerät den Eintrag wiederbelebt).
    static func delete<R: RosieRow>(_ type: R.Type, id: String, now: Date, in db: Database) throws {
        guard var row = try R.fetchOne(db, key: id), row.deleted_at == nil else { return }
        guard row.format <= RosieFormat.current else {
            throw FeedingFailure.invalid("Ein Eintrag stammt aus einer neueren Atlas-Version und wird nicht gelöscht.")
        }
        row.deleted_at = now.timeIntervalSince1970
        row.edited_at = now.timeIntervalSince1970
        row.pending = true
        try row.update(db)
    }

    // MARK: Wasser noch unbekannt (Migration `v5-feeding-water`)

    private static let waterUnknownKey = "water_unknown_v1"

    /// Zeilen (`<Tabelle>/<id>`) aus der Zeit vor dem Wasser: Ihr Wasser in iCloud ist hier noch nicht gelesen.
    /// Leeres Wasser bedeutet bei ihnen „unbekannt“; das Hochladen behält dann das Wasser in iCloud.
    static func waterUnknown(_ db: Database) throws -> Set<String> {
        try meta(waterUnknownKey, in: db).map { Set(try JSONDecoder().decode([String].self, from: $0)) } ?? []
    }

    static func markWaterUnknown(_ keys: [String], in db: Database) throws {
        guard !keys.isEmpty else { return }
        try setMeta(waterUnknownKey, JSONEncoder().encode(waterUnknown(db).union(keys).sorted()), in: db)
    }

    /// Nach Übernahme der iCloud-Fassung ist das Wasser bekannt.
    static func markWaterKnown(_ key: String, in db: Database) throws {
        var keys = try waterUnknown(db)
        guard keys.remove(key) != nil else { return }
        try setMeta(waterUnknownKey, keys.isEmpty ? nil : JSONEncoder().encode(keys.sorted()), in: db)
    }

    // MARK: Nur lokale Werte

    static func meta(_ key: String, in db: Database) throws -> Data? {
        try Data.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = ?", arguments: [key])
    }

    static func setMeta(_ key: String, _ value: Data?, in db: Database) throws {
        if let value {
            try db.execute(sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES (?, ?)", arguments: [key, value])
        } else {
            try db.execute(sql: "DELETE FROM local_meta WHERE key = ?", arguments: [key])
        }
    }
}
