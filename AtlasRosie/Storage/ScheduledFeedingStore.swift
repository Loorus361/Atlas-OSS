import Foundation
import GRDB

/// Kleine lokale Warteschlange. Eintragen und Entfernen der Vormerkung sind dieselbe
/// Transaktion: Neustart oder erneutes Aktivieren kann daraus keine zweite Gabe erzeugen.
extension RosieStore {
    static func scheduledFeedings(_ db: Database) throws -> [ScheduledFeeding] {
        try Row.fetchAll(db, sql: "SELECT format, payload FROM scheduled_feeding").map { row in
            guard row["format"] as Int == 1 else {
                throw FeedingFailure.invalid("Eine Vormerkung stammt aus einer neueren Atlas-Version.")
            }
            let value = try JSONDecoder().decode(ScheduledFeeding.self, from: row["payload"] as Data)
            try value.validate(now: .now, scheduling: false)
            return value
        }.sorted { ($0.scheduledAt, $0.id.uuidString) < ($1.scheduledAt, $1.id.uuidString) }
    }

    @discardableResult
    func scheduleMeal(day: String, number: Int?, at time: Date, portions: [FoodPortion], water: Double? = nil,
                      now: Date = .now) throws -> ScheduledFeeding {
        let value = ScheduledFeeding(id: UUID(), day: day, number: number, scheduledAt: time, portions: portions, waterGrams: water)
        try value.validate(now: now, scheduling: true)
        try writer.write { db in
            try Self.checkReservation(day: day, number: number, in: db)
            try Self.saveScheduled(value, in: db)
            try Self.setMeta(Self.feedingDraftKey, nil, in: db) // Vorbereitete Mengen sind damit verbraucht.
        }
        return value
    }

    func updateScheduledMeal(_ original: ScheduledFeeding, at time: Date, grams: [Double], water: Double?, now: Date = .now) throws {
        guard grams.count == original.portions.count else { throw FeedingFailure.invalid("Mengen prüfen.") }
        let value = ScheduledFeeding(id: original.id, day: original.day, number: original.number, scheduledAt: time,
                                    portions: zip(original.portions, grams).map { FoodPortion(food: $0.food, grams: $1) },
                                    waterGrams: water)
        try value.validate(now: now, scheduling: true)
        try writer.write { db in
            guard try Self.scheduledFeedings(db).contains(original), original.scheduledAt > now else {
                throw FeedingFailure.invalid("Diese Vormerkung ist inzwischen fällig oder wurde geändert. Bitte neu öffnen.")
            }
            try Self.checkReservation(day: value.day, number: value.number, excluding: value.id, in: db)
            try Self.saveScheduled(value, in: db)
        }
    }

    func cancelScheduledMeal(_ id: UUID) throws {
        try writer.write { db in
            guard try Self.scheduledFeedings(db).contains(where: { $0.id == id }) else {
                throw FeedingFailure.invalid("Die Vormerkung wurde bereits eingetragen oder entfernt. Bitte den Verlauf prüfen.")
            }
            try db.execute(sql: "DELETE FROM scheduled_feeding WHERE id = ?", arguments: [id.uuidString.lowercased()])
        }
    }

    /// Bei einer inzwischen anderweitig erfassten Mahlzeit bleibt die Vormerkung zur Prüfung sichtbar.
    /// Nie eine vorhandene Gabe überschreiben oder einen Löschvermerk wiederbeleben.
    @discardableResult
    func recordDueFeedings(now: Date = .now) throws -> Int {
        try writer.write { db in
            var inserted = 0
            for value in try Self.scheduledFeedings(db) where value.scheduledAt <= now {
                let key = value.id.uuidString.lowercased()
                if try StoredMealRow.fetchOne(db, key: key) == nil {
                    if let number = value.number,
                       try StoredMealRow.filter(sql: "day = ? AND meal_number = ? AND deleted_at IS NULL",
                                                arguments: [value.day, number]).fetchCount(db) > 0 { continue }
                    try Self.upsert(try StoredMealRow(value.entry), now: now, in: db)
                    inserted += 1
                }
                try db.execute(sql: "DELETE FROM scheduled_feeding WHERE id = ?", arguments: [key])
            }
            return inserted
        }
    }

    static func checkReservation(day: String, number: Int?, excluding id: UUID? = nil, in db: Database) throws {
        guard let number else { return }
        guard try StoredMealRow.filter(sql: "day = ? AND meal_number = ? AND deleted_at IS NULL",
                                       arguments: [day, number]).fetchCount(db) == 0 else {
            throw FeedingFailure.invalid("Mahlzeit \(number) ist inzwischen schon erfasst.")
        }
        guard try !scheduledFeedings(db).contains(where: { $0.id != id && $0.day == day && $0.number == number }) else {
            throw FeedingFailure.invalid("Mahlzeit \(number) ist bereits vorgemerkt.")
        }
    }

    private static func saveScheduled(_ value: ScheduledFeeding, in db: Database) throws {
        try db.execute(sql: "INSERT OR REPLACE INTO scheduled_feeding (id, format, payload) VALUES (?, 1, ?)",
                       arguments: [value.id.uuidString.lowercased(), try JSONEncoder().encode(value)])
    }
}

extension RosieContent {
    /// Gegebene Fütterungen plus noch nicht übernommene Vormerkungen. Nur für Vorschläge und deren
    /// Prüfung beim Eintragen, nie für „gegeben“, Verlauf oder Gassi.
    var mealsWithReservations: [MealEntry] {
        let reserved = scheduledFeedings.filter { value in
            !meals.contains { $0.id == value.id || (value.number != nil && $0.day == value.day && $0.number == value.number) }
        }
        return meals + reserved.map(\.entry)
    }
}
