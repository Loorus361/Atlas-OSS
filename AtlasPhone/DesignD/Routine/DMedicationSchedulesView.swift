import SwiftUI

/// Einnahmezeiten (Bereich Rosie → Medikamente, Issue #84): laufende und künftige Einnahmezeiten nach Uhrzeit;
/// Antippen öffnet die Bearbeitung, unten „Einnahmezeit hinzufügen“. Gleiche Regeln wie am Mac.
struct DMedicationSchedulesView: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(DNavigation.self) private var nav

    var body: some View {
        DRoutinePage(kicker: "Rosie · Medikamente", title: "Einnahmezeiten") {
            if rosie.currentSchedules.isEmpty {
                PaperFootnote("Noch keine Einnahmezeiten eingerichtet.")
            } else {
                PaperGroup {
                    ForEach(Array(rosie.currentSchedules.enumerated()), id: \.element.id) { index, schedule in
                        if index > 0 { PaperDivider().padding(.leading, 16) }
                        row(schedule)
                    }
                }
            }
            PaperFootnote("Ab der Uhrzeit steht das Medikament in Heute als fällig. Änderungen gelten ab dem gewählten Tag; "
                + "frühere Gaben bleiben unverändert.")
        } bottom: {
            PaperPrimaryButton(title: "Einnahmezeit hinzufügen", disabled: rosie.store == nil) {
                nav.push(.routine(.medicationSchedule(nil)))
            }
        }
    }

    private func lastDay(before end: String) -> String {
        DayKey.string(DayKey.calendar.date(byAdding: .day, value: -1, to: DayKey.date(end)!)!)
    }

    @ViewBuilder private func row(_ schedule: MedicationSchedule) -> some View {
        let dose = RosieText.dose(amount: schedule.amount, unit: schedule.unit)
        if let end = schedule.endDate {
            DEntryLine(title: schedule.name, detail: dose, trailing: "\(schedule.timeLabel)\nbis \(RosieText.dayTitle(lastDay(before: end), today: rosie.today))")
                .padding(.horizontal, 16).padding(.vertical, 4)
        } else {
            let start = schedule.startDate > rosie.today ? " · ab \(RosieText.dayTitle(schedule.startDate, today: rosie.today))" : ""
            PaperLinkRow(title: schedule.name, value: "\(schedule.timeLabel)\n\(dose)\(start)") {
                nav.push(.routine(.medicationSchedule(schedule.id)))
            }
        }
    }
}

/// Eine Einnahmezeit anlegen (`scheduleID == nil`) oder ändern: Medikament, Menge, Einheit, Uhrzeit, gültig ab.
/// Bestehende lassen sich ab morgen beenden; ein Medikament ohne erfasste Gaben lässt sich löschen.
struct DMedicationScheduleEditor: View {
    let scheduleID: UUID?
    @Environment(RosieModel.self) private var rosie
    @Environment(\.dismiss) private var dismiss
    @State private var medicationID = Self.newMedication
    @State private var name = ""
    @State private var amount = ""
    @State private var unit = ""
    @State private var time = Date.now
    @State private var start = Date.now
    @State private var loaded = false
    @State private var confirmStop = false
    @State private var confirmDelete = false
    @State private var error: String?

    private static let newMedication = "neu"
    private var original: MedicationSchedule? { scheduleID.flatMap { id in rosie.content.schedules.first { $0.id == id } } }
    private var earliest: Date { DayKey.date(original.map(rosie.earliestChange) ?? rosie.today)! }
    private var resolvedName: String {
        medicationID == Self.newMedication ? name.trimmingCharacters(in: .whitespacesAndNewlines)
            : rosie.medicationChoices.first { $0.id == medicationID }?.name ?? name
    }
    private var valid: Bool {
        ![resolvedName, amount, unit].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        DRoutinePage(kicker: "Rosie · Einnahmezeit", title: original?.name ?? "Neue Einnahmezeit") {
            if scheduleID != nil && original == nil {
                PaperFootnote("Diese Einnahmezeit gibt es nicht mehr.", warning: true)
            } else {
                form
            }
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: !valid || rosie.store == nil || (scheduleID != nil && original == nil)) { save() }
        }
        // Uhrzeiten und Tage gelten in Berlin wie überall in Rosie.
        .environment(\.timeZone, DayKey.calendar.timeZone)
        .confirmationDialog("Einnahmezeit ab morgen beenden?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Ab morgen beenden", role: .destructive) {
                guard let original else { return }
                if rosie.stopSchedule(original) { dismiss() } else { takeError() }
            }
        } message: {
            Text("Heute bleibt sie bestehen. Erfasste Gaben bleiben erhalten; für eine spätere Fortsetzung eine neue Einnahmezeit einrichten.")
        }
        .confirmationDialog("Medikament löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Medikament löschen", role: .destructive) {
                guard let original else { return }
                if rosie.deleteMedication(original.medicationID) { dismiss() } else { takeError() }
            }
        } message: {
            Text("\(original?.name ?? "Das Medikament") und alle zugehörigen Einnahmezeiten werden entfernt. Es wurden noch keine Gaben erfasst.")
        }
        .feedingErrorAlert($error)
        .onAppear(perform: load)
    }

    @ViewBuilder private var form: some View {
        PaperGroup {
            if original == nil {
                PaperFieldRow("Medikament") {
                    Picker("Medikament", selection: $medicationID) {
                        ForEach(rosie.medicationChoices, id: \.id) { Text($0.name).tag($0.id) }
                        Text("Neues Medikament …").tag(Self.newMedication)
                    }
                    .labelsHidden()
                    .onChange(of: medicationID) { _, id in fill(id) }
                }
                if medicationID == Self.newMedication {
                    PaperDivider().padding(.leading, 16)
                    PaperFieldRow("Name") {
                        TextField("Name", text: $name, prompt: Text("Name des Medikaments"))
                            .multilineTextAlignment(.trailing)
                    }
                }
                PaperDivider().padding(.leading, 16)
            }
            PaperFieldRow("Menge") {
                TextField("Menge", text: $amount, prompt: Text("z. B. 1/2"))
                    .multilineTextAlignment(.trailing).monospacedDigit()
            }
            PaperDivider().padding(.leading, 16)
            PaperFieldRow("Einheit") { DMedicationUnitMenu(unit: $unit) }
            if let parsed = MedicationUnit(text: unit), parsed.kind.isSpoon {
                PaperSegments(label: "Füllung", options: MedicationUnit.Fill.allCases.map { ($0, $0.rawValue) },
                              selection: Binding(get: { parsed.fill }, set: { unit = MedicationUnit(kind: parsed.kind, fill: $0).text }))
                    .padding(.horizontal, 12).padding(.bottom, 10)
            }
        }
        PaperGroup {
            PaperFieldRow("Uhrzeit") {
                DatePicker("Uhrzeit", selection: $time, displayedComponents: .hourAndMinute).labelsHidden()
            }
            PaperDivider().padding(.leading, 16)
            PaperFieldRow("Gültig ab") {
                DatePicker("Gültig ab", selection: $start, in: earliest..., displayedComponents: .date).labelsHidden()
            }
        }
        if let original, earliest > DayKey.date(rosie.today)!, original.startDate <= rosie.today {
            PaperFootnote("Heute ist schon eine Gabe erfasst; Änderungen gelten frühestens ab morgen.")
        }
        if let original, original.endDate == nil {
            PaperDestructiveButton(title: "Ab morgen beenden") { confirmStop = true }
            if rosie.canDeleteMedication(original.medicationID) {
                PaperDestructiveButton(title: "Medikament löschen") { confirmDelete = true }
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        start = earliest
        if let original {
            medicationID = original.medicationID
            name = original.name; amount = original.amount; unit = original.unit
            time = Self.date(minute: original.dueMinute ?? original.slot.suggestedMinute)
        } else {
            time = Self.date(minute: MedicationSlot.morning.suggestedMinute)
            if let first = rosie.medicationChoices.first { medicationID = first.id; fill(first.id) }
        }
    }

    private func fill(_ id: String) {
        guard original == nil else { return }
        let defaults = rosie.medicationDefaults(id: id)
        amount = defaults?.amount ?? ""; unit = defaults?.unit ?? ""
    }

    private func save() {
        let parts = DayKey.calendar.dateComponents([.hour, .minute], from: time)
        let schedule = MedicationSchedule(
            medicationID: medicationID == Self.newMedication ? UUID().uuidString : medicationID,
            name: resolvedName, amount: amount.trimmingCharacters(in: .whitespacesAndNewlines),
            unit: unit.trimmingCharacters(in: .whitespacesAndNewlines), dueMinute: parts.hour! * 60 + parts.minute!,
            startDate: DayKey.string(start), endDate: original?.endDate)
        let saved = if let original { rosie.editSchedule(original, to: schedule) } else { rosie.addSchedule(schedule) }
        if saved { dismiss() } else { takeError() }
    }

    private func takeError() { error = rosie.error; rosie.error = nil }

    private static func date(minute: Int) -> Date {
        DayKey.calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: .now) ?? .now
    }
}

/// Einheit aus fester Auswahl als Menü (wie `MedicationUnitPicker` am Mac); ein älterer Freitext bleibt wählbar.
private struct DMedicationUnitMenu: View {
    @Binding var unit: String
    private var parsed: MedicationUnit? { MedicationUnit(text: unit) }

    var body: some View {
        Picker("Einheit", selection: Binding<String>(
            get: { parsed?.kind.rawValue ?? unit },
            set: { value in
                guard let kind = MedicationUnit.Kind(rawValue: value) else { return }
                unit = MedicationUnit(kind: kind, fill: parsed?.fill ?? .unspecified).text
            })) {
            if unit.isEmpty { Text("Auswählen").tag("") }
            ForEach(MedicationUnit.Kind.allCases) { Text($0.rawValue).tag($0.rawValue) }
            if !unit.isEmpty, parsed == nil { Text("\(unit) (bisher)").tag(unit) }
        }
        .labelsHidden()
    }
}
