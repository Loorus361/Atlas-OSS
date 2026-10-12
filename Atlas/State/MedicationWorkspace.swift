import Foundation

extension FeedingWorkspace {
    @discardableResult func addSchedule(_ schedule: MedicationSchedule) -> Bool {
        perform {
            var next = document
            next.schedules = try MedicationScheduleRules.adding(schedule, to: document.schedules, today: today)
            try commit(next); showNotice("Einnahmezeit gespeichert.")
        }
    }
    func stopSchedule(_ schedule: MedicationSchedule) {
        _ = perform {
            guard document.schedules.contains(where: { $0.id == schedule.id }) else { return }
            var next = document
            next.schedules = MedicationScheduleRules.stopping(schedule, in: document.schedules, now: currentInstant)
            try commit(next); showNotice("Einnahmezeit ab morgen beendet.")
        }
    }
    func administration(for schedule: MedicationSchedule) -> MedicationAdministration? {
        document.administrations.first { $0.scheduleID == schedule.id && $0.day == selectedDay && $0.voidedAt == nil }
    }
    func give(_ schedule: MedicationSchedule) {
        _ = perform {
            guard let schedule = document.schedules.first(where: { $0.id == schedule.id }),
                  isToday, schedule.applies(to: selectedDay), administration(for: schedule) == nil else { return }
            var next = document
            next.administrations.append(MedicationAdministration(scheduleID: schedule.id, day: selectedDay,
                name: schedule.name, amount: schedule.amount, unit: schedule.unit, slot: schedule.slot, givenAt: currentInstant))
            try commit(next); showNotice("Medikamentengabe lokal gespeichert.")
        }
    }
    func undoDose(_ dose: MedicationAdministration) {
        _ = perform {
            var next = document
            guard let index = next.administrations.firstIndex(where: { $0.id == dose.id }) else { return }
            next.administrations[index].voidedAt = currentInstant
            try commit(next); showNotice("Gabe gelöscht.")
        }
    }

    @discardableResult func correctDose(_ dose: MedicationAdministration, amount: String, unit: String, at time: Date) -> Bool {
        perform {
            guard let index = document.administrations.firstIndex(where: { $0.id == dose.id && $0.voidedAt == nil }),
                  DayKey.string(time) == dose.day, time <= currentInstant,
                  !amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw FeedingFailure.invalid("Menge, Einheit und Uhrzeit am ursprünglichen Tag prüfen.")
            }
            var next = document
            next.administrations[index].voidedAt = currentInstant
            next.administrations.append(MedicationAdministration(scheduleID: dose.scheduleID, day: dose.day,
                name: dose.name, amount: amount, unit: unit, slot: dose.slot, givenAt: time, medicationID: dose.medicationID))
            try commit(next); showNotice("Gabe korrigiert. Im Verlauf werden die korrigierten Angaben angezeigt.")
        }
    }
}

extension FeedingWorkspace {
    @discardableResult func recordSingleDose(_ draft: MedicationDoseDraft, at instant: Date) -> Bool {
        perform {
            guard DayKey.string(instant) == today, instant <= currentInstant else {
                throw FeedingFailure.invalid("Eine einzelne Gabe kann für heute bis zur aktuellen Uhrzeit erfasst werden.")
            }
            guard ![draft.medicationID, draft.name, draft.amount, draft.unit].contains(where: {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }) else { throw FeedingFailure.invalid("Medikament, Menge und Einheit ausfüllen.") }
            guard !document.administrations.contains(where: { $0.id == draft.id }) else {
                throw FeedingFailure.invalid("Diese Gabe wurde bereits gespeichert.")
            }
            var next = document
            next.administrations.append(MedicationAdministration(id: draft.id, scheduleID: nil, day: today,
                name: draft.name, amount: draft.amount, unit: draft.unit, slot: nil, givenAt: instant,
                medicationID: draft.medicationID))
            try commit(next)
            showNotice("Medikamentengabe gespeichert.")
        }
    }

    @discardableResult func editSchedule(_ original: MedicationSchedule, replacement: MedicationSchedule) -> Bool {
        perform {
            var next = document
            next.schedules = try MedicationScheduleRules.editing(original, to: replacement, in: document.schedules,
                                                                 doses: document.administrations, today: today)
            try commit(next); showNotice("Einnahmezeit aktualisiert. Frühere Gaben bleiben erhalten.")
        }
    }
}

extension FeedingWorkspace {
    var medicationChoices: [ImportedMedication] {
        var items = archive?.medications ?? []
        for schedule in document.schedules where !items.contains(where: { $0.id == schedule.medicationID }) {
            items.append(ImportedMedication(id: schedule.medicationID, name: schedule.name))
        }
        for dose in document.administrations {
            if let id = dose.medicationID, !items.contains(where: { $0.id == id }) {
                items.append(ImportedMedication(id: id, name: dose.name))
            }
        }
        return items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    func medicationDefaults(id: String) -> (amount: String, unit: String)? {
        if let dose = document.administrations.last(where: { $0.medicationID == id && $0.voidedAt == nil }) { return (dose.amount, dose.unit) }
        if let existing = document.schedules.last(where: { $0.medicationID == id }) { return (existing.amount, existing.unit) }
        return archive?.medicationDefaults(id: id, on: today)
    }
}


extension FeedingWorkspace {
    func canDeleteMedication(_ id: String) -> Bool {
        MedicationScheduleRules.canDelete(medicationID: id, schedules: document.schedules, doses: document.administrations)
    }

    @discardableResult func deleteMedication(_ id: String) -> Bool {
        perform {
            var next = document
            next.schedules = try MedicationScheduleRules.deleting(medicationID: id, from: document.schedules,
                                                                  doses: document.administrations)
            try commit(next)
            showNotice("Medikament und Einnahmezeiten gelöscht.")
        }
    }
}
