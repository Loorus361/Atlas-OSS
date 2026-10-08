import Foundation
import GRDB
#if canImport(AtlasRhythmLogic)
import AtlasRhythmLogic
#endif

/// Rhythmen in der lokalen Tabelle `private_routine` (Migration `v2-local-routines`). Nicht abgeglichen, kein
/// „noch hochzuladen“, nicht Teil des Serverbestands. Zeilen in unbekanntem Format bleiben unangetastet.
extension PrivateStore {
    static let routineFormat = 1

    /// Lesbare Rhythmen; unlesbare Zeilen werden gemeldet und weder gezeigt noch überschrieben.
    static func readRoutines(_ db: Database, errors: inout [String]) throws -> [PrivateRoutineSubject: PrivateRoutine] {
        var values: [PrivateRoutineSubject: PrivateRoutine] = [:]
        for row in try Row.fetchAll(db, sql: "SELECT subject, format, payload FROM private_routine ORDER BY subject") {
            let key: String = row["subject"]
            let format: Int = row["format"]
            do {
                guard format == routineFormat else {
                    throw PrivateError.invalid("Rhythmus aus einer neueren Atlas-Version.")
                }
                guard let subject = PrivateRoutineSubject(key: key) else { throw PrivateError.invalid("Unbekannter Rhythmus.") }
                let data: Data = row["payload"]
                values[subject] = try JSONDecoder().decode(PrivateRoutinePayload.self, from: data).routine()
            } catch {
                errors.append("private_routine \(key): \(error.localizedDescription)")
            }
        }
        return values
    }

    /// Setzt oder entfernt (`nil`) den Rhythmus. Ein bestehender lesbarer Rhythmus behält seinen Starttag, damit eine
    /// Regeländerung ab dem letzten Eintrag wirkt; ein neuer beginnt `today`.
    func setRhythm(_ rhythm: Rhythm?, for subject: PrivateRoutineSubject, today: String) throws {
        if let rhythm, let message = rhythm.validationMessage { throw PrivateError.invalid(message) }
        _ = try PrivateDay.date(today)
        try writer.write { db in
            if case .tracker(let id) = subject, rhythm != nil {
                // Rhythmen nur für vorhandene Tracker anlegen; Entfernen bleibt immer möglich.
                _ = try Self.require(PrivateTrackerRow.self, id, in: db)
            }
            let existing = try Row.fetchOne(db, sql: "SELECT format, payload FROM private_routine WHERE subject = ?",
                                            arguments: [subject.key])
            if let existing, (existing["format"] as Int) != Self.routineFormat {
                throw PrivateError.invalid("Dieser Rhythmus stammt aus einer neueren Atlas-Version und wird nicht geändert.")
            }
            // Ein vorhandener, aber unlesbarer Rhythmus wird weder entfernt noch ersetzt (Starttag unbekannt).
            let previous: PrivateRoutine? = try existing.map { row in
                let data: Data = row["payload"]
                do { return try JSONDecoder().decode(PrivateRoutinePayload.self, from: data).routine() }
                catch { throw PrivateError.invalid("Der gespeicherte Rhythmus ist nicht lesbar und wird nicht geändert.") }
            }
            guard let rhythm else {
                try db.execute(sql: "DELETE FROM private_routine WHERE subject = ?", arguments: [subject.key])
                return
            }
            let routine = PrivateRoutine(rhythm: rhythm, startDay: previous?.startDay ?? today)
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            try db.execute(sql: "INSERT OR REPLACE INTO private_routine (subject, format, payload) VALUES (?, ?, ?)",
                           arguments: [subject.key, Self.routineFormat, try encoder.encode(PrivateRoutinePayload(routine))])
        }
    }
}
