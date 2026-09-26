import Foundation

extension FeedingWorkspace {
    @discardableResult func addSchedule(_ schedule: MedicationSchedule) -> Bool {
        perform {
            try schedule.validate()
            guard schedule.startDate >= today else { throw FeedingFailure.invalid("Neue Einnahmezeiten können ab heute gelten.") }
            guard !document.schedules.contains(where: { $0.medicationID == schedule.medicationID && $0.slot == schedule.slot && ($0.endDate == nil || $0.endDate! > schedule.startDate) }) else {
                throw FeedingFailure.invalid("Für dieses Medikament ist diese Tageszeit bereits eingerichtet.")
            }
            var next = document; next.schedules.append(schedule)
            try commit(next); showNotice("Einnahmezeit gespeichert.")
        }
    }
    func stopSchedule(_ schedule: MedicationSchedule) {
        _ = perform {
            var next = document
            guard let index = next.schedules.firstIndex(where: { $0.id == schedule.id }) else { return }
            let tomorrow = DayKey.calendar.date(byAdding: .day, value: 1, to: currentInstant)!
            next.schedules[index].endDate = DayKey.string(tomorrow)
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
            try replacement.validate()
            guard let index = document.schedules.firstIndex(where: { $0.id == original.id }),
                  replacement.startDate >= today else { throw FeedingFailure.invalid("Eine Einnahmezeit kann ab heute geändert werden.") }
            guard !document.administrations.contains(where: { $0.scheduleID == original.id && $0.voidedAt == nil && $0.day >= replacement.startDate }) else {
                throw FeedingFailure.invalid("Für diese Einnahmezeit ist bereits eine Gabe erfasst. Die Änderung kann ab morgen gelten.")
            }
            guard !document.schedules.contains(where: {
                $0.id != original.id && $0.medicationID == replacement.medicationID && $0.slot == replacement.slot &&
                ($0.endDate == nil || $0.endDate! > replacement.startDate) &&
                (replacement.endDate == nil || $0.startDate < replacement.endDate!)
            }) else { throw FeedingFailure.invalid("Diese Einnahmezeit ist bereits eingerichtet.") }
            var next = document
            // Beginnt die alte Einnahmezeit nicht vor der neuen, bliebe beim Beenden ein leerer Zeitraum
            // (Ende = Beginn), den der Server ablehnt. Ihre Gaben sind dann alle zurückgenommen (Prüfung oben)
            // und tragen ihre Angaben selbst; die Einnahmezeit wird deshalb direkt ersetzt.
            if original.startDate >= replacement.startDate {
                var updated = replacement; updated.id = original.id
                next.schedules[index] = updated
            } else {
                next.schedules[index].endDate = replacement.startDate
                next.schedules.append(replacement)
            }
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
        let scheduleIDs = Set(document.schedules.filter { $0.medicationID == id }.map(\.id))
        return !scheduleIDs.isEmpty &&
            !document.administrations.contains { dose in
                dose.medicationID == id || dose.scheduleID.map { scheduleIDs.contains($0) } == true
            }
    }

    @discardableResult func deleteMedication(_ id: String) -> Bool {
        perform {
            guard canDeleteMedication(id) else {
                throw FeedingFailure.invalid("Dieses Medikament hat bereits lokal erfasste Gaben. Beende stattdessen seine Einnahmezeiten; die Historie bleibt erhalten.")
            }
            var next = document
            next.schedules.removeAll { $0.medicationID == id }
            try commit(next)
            showNotice("Medikament und Einnahmezeiten gelöscht.")
        }
    }
}
