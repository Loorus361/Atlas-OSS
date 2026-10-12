import SwiftUI

struct MedicationScheduleForm: View {
    let workspace: FeedingWorkspace
    var singleDose = false
    var editing: MedicationSchedule?
    @State private var medicationID = "new"
    @State private var name = ""
    @State private var amount = ""
    @State private var unit = ""
    /// Uhrzeit der Einnahmezeit (Issue #84); nur Stunde und Minute zählen.
    @State private var dueTime = Date()
    @State private var dueTimeValid = true
    @State private var start = Date()
    @State private var time = Date()
    @State private var timeValid = true
    @State private var validation: String?
    @Environment(\.dismiss) private var dismiss
    private var title: String { singleDose ? "Medikamentengabe erfassen" : editing == nil ? "Einnahmezeit einrichten" : "Einnahmezeit bearbeiten" }
    @State private var doseID = UUID()
    @State private var customTime = false
    var body: some View {
        FormSheet(title: title, subtitle: singleDose ? "Heute · \(DayKey.display(workspace.today))" : "Regelmäßige Einnahme",
                  height: (singleDose ? 360 : 380) + (MedicationUnit(text: unit)?.kind.isSpoon == true ? 36 : 0), validation: validation,
                  primaryTitle: singleDose ? "Gabe speichern" : "Einnahmezeit speichern",
                  primaryDisabled: singleDose ? customTime && !timeValid : !dueTimeValid, primary: save) {
            Section {
                Picker("Medikament", selection: $medicationID) {
                    ForEach(workspace.medicationChoices) { Text($0.name).tag($0.id) }
                    Divider()
                    Text("Neues Medikament …").tag("new")
                }
                .disabled(editing != nil)
                if medicationID == "new" { TextField("Name", text: $name, prompt: Text("Name des Medikaments")) }
                TextField("Menge", text: $amount, prompt: Text("z. B. 1/2"))
                MedicationUnitPicker(unit: $unit)
            }
            if singleDose {
                Section {
                    Picker("Gegeben", selection: $customTime) {
                        Text("Jetzt").tag(false)
                        Text("Andere Uhrzeit").tag(true)
                    }.pickerStyle(.segmented)
                    if customTime {
                        HStack { Text("Gegeben um"); Spacer(); AtlasTimeInput(time: $time, valid: $timeValid) }
                    }
                } footer: {
                    if !previousTimes.isEmpty {
                        Text("Heute bereits erfasst: " + previousTimes.joined(separator: " · ")).foregroundStyle(Palette.muted)
                    }
                }
            } else {
                Section {
                    LabeledContent("Uhrzeit") { AtlasTimeInput(time: $dueTime, valid: $dueTimeValid) }
                    LabeledContent("Gültig ab") { AtlasDateButton(date: $start, lowerBound: DayKey.date(workspace.today)) }
                }
            }
        }
        .onAppear {
            start = DayKey.date(workspace.today)!
            time = workspace.currentInstant
            dueTime = Self.date(minute: editing.map { $0.dueMinute ?? $0.slot.suggestedMinute } ?? MedicationSlot.morning.suggestedMinute)
            if let editing {
                medicationID = editing.medicationID
                name = editing.name; amount = editing.amount; unit = editing.unit
                start = DayKey.date(MedicationScheduleRules.earliestChange(of: editing, doses: workspace.document.administrations,
                                                                           today: workspace.today))!
            } else if let first = workspace.medicationChoices.first {
                medicationID = first.id
                fillMedication(first.id)
            }
        }
        .onChange(of: medicationID) { _, id in if editing == nil { fillMedication(id) } }
        .onChange(of: customTime) { _, custom in if custom { time = workspace.currentInstant } }
    }
    private var previousTimes: [String] {
        let imported = workspace.archive?.doses(on: workspace.today)
            .filter { $0.name == name }.compactMap(\.givenAt) ?? []
        let local = workspace.document.administrations.filter { $0.day == workspace.today && $0.name == name && $0.voidedAt == nil }.map(\.givenAt)
        return (imported + local).sorted().map(DayKey.time)
    }
    private static func date(minute: Int) -> Date {
        DayKey.calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: .now) ?? .now
    }
    private func fillMedication(_ id: String) {
        name = workspace.medicationChoices.first { $0.id == id }?.name ?? ""
        let defaults = workspace.medicationDefaults(id: id)
        amount = defaults?.amount ?? ""
        unit = defaults?.unit ?? ""
    }
    private func save() {
        let selected = workspace.medicationChoices.first { $0.id == medicationID }
        let parts = DayKey.calendar.dateComponents([.hour, .minute], from: dueTime)
        let schedule = MedicationSchedule(medicationID: selected?.id ?? UUID().uuidString,
            name: selected?.name ?? name.trimmingCharacters(in: .whitespacesAndNewlines),
            amount: amount.trimmingCharacters(in: .whitespacesAndNewlines), unit: unit.trimmingCharacters(in: .whitespacesAndNewlines),
            dueMinute: parts.hour! * 60 + parts.minute!, startDate: DayKey.string(start), endDate: editing?.endDate)
        let success: Bool
        if singleDose {
            success = workspace.recordSingleDose(MedicationDoseDraft(id: doseID, medicationID: schedule.medicationID,
                name: schedule.name, amount: schedule.amount, unit: schedule.unit), at: customTime ? time : workspace.currentInstant)
        }
        else if let editing { success = workspace.editSchedule(editing, replacement: schedule) }
        else { success = workspace.addSchedule(schedule) }
        if success { dismiss() } else { validation = workspace.error; workspace.clearError() }
    }
}
