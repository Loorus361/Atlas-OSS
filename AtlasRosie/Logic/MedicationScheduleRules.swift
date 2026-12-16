import Foundation

/// Fachregeln zum Einrichten, Ändern, Beenden und Löschen von Einnahmezeiten, gemeinsam für Mac (`FeedingWorkspace`)
/// und iPhone (`RosieStore`). Rechnet nur auf Werten; Speichern und Abgleich übernimmt der Aufrufer.
/// Frühere Gaben bleiben unangetastet: Sie tragen Name, Menge, Einheit und Tageszeit selbst.
enum MedicationScheduleRules {
    /// Neue Einnahmezeit ab `startDate` (frühestens heute). Dasselbe Medikament zur selben Zeit darf nicht doppelt laufen.
    static func adding(_ schedule: MedicationSchedule, to schedules: [MedicationSchedule], today: String) throws -> [MedicationSchedule] {
        try schedule.validate()
        guard schedule.startDate >= today else { throw FeedingFailure.invalid("Neue Einnahmezeiten können ab heute gelten.") }
        guard !schedules.contains(where: { $0.sameTime(as: schedule) && overlaps($0, schedule) }) else {
            throw FeedingFailure.invalid("Für dieses Medikament ist diese Uhrzeit bereits eingerichtet.")
        }
        return schedules + [schedule]
    }

    /// Ändert eine Einnahmezeit ab `replacement.startDate`. Ist dafür schon eine Gabe erfasst, gilt die Änderung
    /// frühestens ab morgen. Beginnt die alte Einnahmezeit früher, endet sie am Vortag und die neue entsteht daneben;
    /// sonst wird sie direkt ersetzt (ein leerer Zeitraum Ende = Beginn wäre für den Server ungültig).
    static func editing(_ original: MedicationSchedule, to replacement: MedicationSchedule, in schedules: [MedicationSchedule],
                        doses: [MedicationAdministration], today: String) throws -> [MedicationSchedule] {
        try replacement.validate()
        guard let index = schedules.firstIndex(where: { $0.id == original.id }), replacement.startDate >= today else {
            throw FeedingFailure.invalid("Eine Einnahmezeit kann ab heute geändert werden.")
        }
        // Beim Teilen darf das alte Ende nicht über einen Folgeabschnitt hinaus verschoben werden.
        if let end = original.endDate, replacement.startDate > end {
            throw FeedingFailure.invalid("Die Änderung muss spätestens am Tag nach der letzten geplanten Gabe beginnen.")
        }
        guard !doses.contains(where: { $0.scheduleID == original.id && $0.voidedAt == nil && $0.day >= replacement.startDate }) else {
            throw FeedingFailure.invalid("Für diese Einnahmezeit ist bereits eine Gabe erfasst. Die Änderung kann ab morgen gelten.")
        }
        guard !schedules.contains(where: { $0.id != original.id && $0.sameTime(as: replacement) && overlaps($0, replacement) }) else {
            throw FeedingFailure.invalid("Diese Einnahmezeit ist bereits eingerichtet.")
        }
        var next = schedules
        if original.startDate >= replacement.startDate {
            var updated = replacement; updated.id = original.id
            next[index] = updated
        } else {
            next[index].endDate = replacement.startDate
            next.append(replacement)
        }
        return next
    }

    /// Frühester Beginn einer Änderung: heute, oder morgen, wenn heute schon gegeben wurde.
    static func earliestChange(of schedule: MedicationSchedule, doses: [MedicationAdministration], today: String) -> String {
        let start = max(schedule.startDate, today)
        let givenToday = doses.contains { $0.scheduleID == schedule.id && $0.day == start && $0.voidedAt == nil }
        return givenToday ? DayKey.string(DayKey.calendar.date(byAdding: .day, value: 1, to: DayKey.date(start)!)!) : start
    }

    /// Beendet eine Einnahmezeit ab morgen; heute bleibt sie bestehen.
    static func stopping(_ schedule: MedicationSchedule, in schedules: [MedicationSchedule], now: Date) -> [MedicationSchedule] {
        var next = schedules
        guard let index = next.firstIndex(where: { $0.id == schedule.id }) else { return next }
        let tomorrow = DayKey.string(DayKey.calendar.date(byAdding: .day, value: 1, to: now)!)
        // Beginnt sie erst nach morgen, bliebe ein leerer Zeitraum; dann entfällt sie ganz (keine Gaben möglich).
        if next[index].startDate >= tomorrow { next.remove(at: index) } else { next[index].endDate = tomorrow }
        return next
    }

    /// Ein Medikament samt Einnahmezeiten darf nur gelöscht werden, solange keine Gabe darauf verweist
    /// (auch zurückgenommene schützen). Sonst bleibt nur Beenden.
    static func canDelete(medicationID id: String, schedules: [MedicationSchedule], doses: [MedicationAdministration]) -> Bool {
        let scheduleIDs = Set(schedules.filter { $0.medicationID == id }.map(\.id))
        return !scheduleIDs.isEmpty && !doses.contains { dose in
            dose.medicationID == id || dose.scheduleID.map { scheduleIDs.contains($0) } == true
        }
    }

    static func deleting(medicationID id: String, from schedules: [MedicationSchedule],
                         doses: [MedicationAdministration]) throws -> [MedicationSchedule] {
        guard canDelete(medicationID: id, schedules: schedules, doses: doses) else {
            throw FeedingFailure.invalid("Dieses Medikament hat bereits erfasste Gaben. Beende stattdessen seine Einnahmezeiten; die Historie bleibt erhalten.")
        }
        return schedules.filter { $0.medicationID != id }
    }

    private static func overlaps(_ a: MedicationSchedule, _ b: MedicationSchedule) -> Bool {
        (a.endDate == nil || a.endDate! > b.startDate) && (b.endDate == nil || a.startDate < b.endDate!)
    }
}
