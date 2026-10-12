import Foundation

/// Einnahmezeiten am iPhone einrichten, ändern, beenden und löschen (Issue #84); Regeln wie am Mac
/// (`MedicationScheduleRules`), gespeichert über `RosieStore` und wie jede Änderung abgeglichen.
extension RosieModel {
    /// Laufende und künftige Einnahmezeiten, nach Uhrzeit.
    var currentSchedules: [MedicationSchedule] {
        content.schedules.filter { $0.endDate.map { $0 > today } ?? true }.sorted(by: MedicationSchedule.byTime)
    }

    /// Bekannte Medikamente aus Einnahmezeiten und Gaben, nach Name.
    var medicationChoices: [(id: String, name: String)] {
        var items: [String: String] = [:]
        for schedule in content.schedules { items[schedule.medicationID] = schedule.name }
        for dose in content.doses { if let id = dose.medicationID, items[id] == nil { items[id] = dose.name } }
        return items.map { ($0.key, $0.value) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Menge und Einheit der letzten gültigen Gabe bzw. Einnahmezeit als Formularvorgabe.
    func medicationDefaults(id: String) -> (amount: String, unit: String)? {
        if let dose = content.doses.filter({ $0.medicationID == id && $0.voidedAt == nil }).max(by: { $0.givenAt < $1.givenAt }) {
            return (dose.amount, dose.unit)
        }
        return content.schedules.last { $0.medicationID == id }.map { ($0.amount, $0.unit) }
    }

    func canDeleteMedication(_ id: String) -> Bool {
        MedicationScheduleRules.canDelete(medicationID: id, schedules: content.schedules, doses: content.doses)
    }

    func earliestChange(of schedule: MedicationSchedule) -> String {
        MedicationScheduleRules.earliestChange(of: schedule, doses: content.doses, today: today)
    }

    @discardableResult func addSchedule(_ schedule: MedicationSchedule) -> Bool {
        perform { try openStore().addSchedule(schedule) }
    }

    @discardableResult func editSchedule(_ original: MedicationSchedule, to replacement: MedicationSchedule) -> Bool {
        perform { try openStore().editSchedule(original, to: replacement) }
    }

    @discardableResult func stopSchedule(_ schedule: MedicationSchedule) -> Bool {
        perform { try openStore().stopSchedule(schedule) }
    }

    @discardableResult func deleteMedication(_ id: String) -> Bool {
        perform { try openStore().deleteMedication(id) }
    }
}
