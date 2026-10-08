import Foundation
import GRDB

/// Richtzeiten in der lokalen Tabelle `meal_target_time` (Migration `v3-local-meal-target-times`). Nicht abgeglichen,
/// nicht Teil des Sicherungsexports und nicht von `hasAnyData` erfasst (sie ersetzen keine Fachdaten).
extension RosieStore {
    static let mealTargetTimeFormat = 1

    /// Lesbare Richtzeiten. Zeilen in unbekanntem Format oder mit ungültigem Wert gelten als unbekannt (keine Richtzeit)
    /// und bleiben unangetastet; der übrige Rosie-Stand bleibt lesbar.
    static func mealTargetTimes(_ db: Database) throws -> MealTargetTimes {
        var value = MealTargetTimes()
        for row in try Row.fetchAll(db, sql: "SELECT meal_number, format, minute FROM meal_target_time") {
            let number: Int = row["meal_number"]
            let format: Int = row["format"]
            let minute: Int = row["minute"]
            guard format == mealTargetTimeFormat, (try? MealTargetTimes.validate(number: number, minute: minute)) != nil
            else { continue }
            value.minutes[number] = minute
        }
        return value
    }

    func mealTargetTimes() throws -> MealTargetTimes { try writer.read(Self.mealTargetTimes) }

    /// Setzt oder entfernt (`nil`) die Richtzeit einer Mahlzeitnummer.
    func setMealTargetTime(number: Int, minute: Int?) throws {
        try setMealTargetTimes([number: minute])
    }

    /// Mehrere Änderungen in einer Transaktion: Entweder gelten alle oder keine. Nicht genannte Nummern bleiben unberührt.
    func setMealTargetTimes(_ changes: [Int: Int?]) throws {
        for (number, minute) in changes { try MealTargetTimes.validate(number: number, minute: minute) }
        try writer.write { db in
            for (number, minute) in changes.sorted(by: { $0.key < $1.key }) {
                if let format = try Int.fetchOne(db, sql: "SELECT format FROM meal_target_time WHERE meal_number = ?",
                                                 arguments: [number]), format != Self.mealTargetTimeFormat {
                    throw FeedingFailure.invalid("Eine Richtzeit stammt aus einer neueren Atlas-Version und wird nicht geändert.")
                }
                if let minute {
                    try db.execute(sql: "INSERT OR REPLACE INTO meal_target_time (meal_number, format, minute) VALUES (?, ?, ?)",
                                   arguments: [number, Self.mealTargetTimeFormat, minute])
                } else {
                    try db.execute(sql: "DELETE FROM meal_target_time WHERE meal_number = ?", arguments: [number])
                }
            }
        }
    }
}
