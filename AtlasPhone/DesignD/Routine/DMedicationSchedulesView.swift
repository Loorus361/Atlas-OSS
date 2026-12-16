import SwiftUI

/// Einnahmezeiten (Bereich Rosie → Medikamente, Issue #84): laufende und künftige Einnahmezeiten nach Uhrzeit;
/// Antippen öffnet die Bearbeitung, unten „Einnahmezeit hinzufügen“. Gleiche Regeln wie am Mac.
struct DMedicationSchedulesView: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(DNavigation.self) private var nav

    private var medications: [MedicationSchedule] {
        var seen = Set<String>()
        return rosie.currentSchedules.filter { seen.insert($0.medicationID).inserted }
    }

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
            if !medications.isEmpty {
                Text("Mit Mahlzeit").font(.headline)
                PaperGroup {
                    ForEach(Array(medications.enumerated()), id: \.element.medicationID) { index, schedule in
                        if index > 0 { PaperDivider().padding(.leading, 16) }
                        let id = schedule.medicationID
                        Toggle(schedule.name, isOn: Binding(
                            get: { !rosie.withoutMeal.contains(id) },
                            set: { enabled in
                                if enabled { rosie.withoutMeal.remove(id) }
                                else { rosie.withoutMeal.insert(id) }
                            }
                        ))
                        .padding(.horizontal, 16).padding(.vertical, 8)
                    }
                }
                PaperFootnote("Gilt für alle Einnahmezeiten des Medikaments auf diesem iPhone. Jede Gabe einzeln abhaken.")
            }
            PaperFootnote("Ab der Uhrzeit steht das Medikament in Heute als fällig. Änderungen gelten ab dem gewählten Tag; "
                + "frühere Gaben bleiben unverändert.")
        } bottom: {
            PaperPrimaryButton(title: "Einnahmezeit hinzufügen", disabled: rosie.store == nil) {
                nav.push(.routine(.medicationSchedule(nil)))
            }
        }
    }

    private func row(_ schedule: MedicationSchedule) -> some View {
        let dose = RosieText.dose(amount: schedule.amount, unit: schedule.unit)
        let start = schedule.startDate > rosie.today ? "\nab " + RosieText.dayTitle(schedule.startDate, today: rosie.today) : ""
        let end = schedule.lastDay.map { "\nbis " + RosieText.dayTitle(DayKey.string($0), today: rosie.today) } ?? ""
        return PaperLinkRow(title: schedule.name, value: "\(schedule.timeLabel)\n\(dose)\(start)\(end)") {
            nav.push(.routine(.medicationSchedule(schedule.id)))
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
    @State private var limited = false
    @State private var last = Date.now
    @State private var changing = false
    @State private var switchDay = Date.now
    @State private var nextAmount = ""
    @State private var strength = ""
    @State private var nextStrength = ""
    @State private var snapshot: MedicationSchedule?
    @State private var closing = false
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
    private var tomorrowAfterStart: Date { DayKey.calendar.date(byAdding: .day, value: 1, to: start)! }
    private var minimumLast: Date { changing ? switchDay : start }
    private var tablet: Bool { unit == "Tablette" }
    private var stale: Bool { !closing && scheduleID != nil && (original == nil || (loaded && snapshot != original)) }
    private var valid: Bool {
        if tablet && !strength.isEmpty && !MedicationUnit.validStrength(strength) { return false }
        if changing {
            guard DayKey.string(switchDay) > DayKey.string(start),
                  !nextAmount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
            if tablet && !nextStrength.isEmpty && !MedicationUnit.validStrength(nextStrength) { return false }
        }
        return DayKey.string(start) >= DayKey.string(earliest) && (!limited || DayKey.string(last) >= DayKey.string(minimumLast)) &&
            ![resolvedName, amount, unit].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        DRoutinePage(kicker: "Rosie · Einnahmezeit", title: original?.name ?? "Neue Einnahmezeit") {
            if stale {
                PaperFootnote("Diese Einnahmezeit hat sich geändert. Bitte neu öffnen.", warning: true)
            } else {
                form
            }
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: !valid || rosie.store == nil || stale) { save() }
        }
        // Uhrzeiten und Tage gelten in Berlin wie überall in Rosie.
        .environment(\.timeZone, DayKey.calendar.timeZone)
        .confirmationDialog("Diesen Abschnitt beenden?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Abschnitt beenden", role: .destructive) {
                guard let original else { return }
                if rosie.stopSchedule(snapshot ?? original) { closeEditor() } else { takeError() }
            }
        } message: {
            Text("Nur dieser Abschnitt endet. Spätere Abschnitte und erfasste Gaben bleiben erhalten.")
        }
        .confirmationDialog("Medikament löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Medikament löschen", role: .destructive) {
                guard let original else { return }
                if rosie.deleteMedication(original.medicationID) { closeEditor() } else { takeError() }
            }
        } message: {
            Text("\(original?.name ?? "Das Medikament") und alle zugehörigen Einnahmezeiten werden entfernt. Es wurden noch keine Gaben erfasst.")
        }
        .saveErrorAlert($error)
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
            if tablet { strengthField($strength) }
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
        course
        if let original, earliest > DayKey.date(rosie.today)!, original.startDate <= rosie.today {
            PaperFootnote("Heute ist schon eine Gabe erfasst; Änderungen gelten frühestens ab morgen.")
        }
        if let original {
            if original.lastDay.map({ DayKey.string($0) > rosie.today }) ?? true {
                PaperDestructiveButton(title: original.startDate > rosie.today ? "Abschnitt entfernen" : "Ab morgen beenden") { confirmStop = true }
            }
            if rosie.canDeleteMedication(original.medicationID) {
                PaperDestructiveButton(title: "Medikament löschen") { confirmDelete = true }
            }
        }
    }

    private func strengthField(_ value: Binding<String>) -> some View {
        PaperFieldRow("mg pro Tablette") {
            TextField("mg pro Tablette", text: value, prompt: Text("optional"))
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder private var course: some View {
        PaperGroup {
            Toggle("Dosierung wechseln", isOn: $changing).padding()
            if changing {
                PaperFieldRow("Wechsel ab") {
                    DatePicker("Wechsel ab", selection: $switchDay, in: tomorrowAfterStart..., displayedComponents: .date).labelsHidden()
                }
                PaperFieldRow("Neue Menge") {
                    TextField("Neue Menge", text: $nextAmount).multilineTextAlignment(.trailing)
                    Text(unit)
                }
                if tablet { strengthField($nextStrength) }
            }
            PaperDivider().padding(.leading, 16)
            Toggle("Enddatum", isOn: $limited).padding()
            if limited {
                PaperFieldRow("Letzter Tag") {
                    DatePicker("Letzter Tag", selection: $last, in: minimumLast..., displayedComponents: .date).labelsHidden()
                }
            }
        }
        .onChange(of: start) { _, _ in
            switchDay = max(switchDay, tomorrowAfterStart)
            last = max(last, minimumLast)
        }
        .onChange(of: changing) { _, enabled in
            if enabled { nextStrength = strength; nextAmount = "" }
            last = max(last, minimumLast)
        }
        .onChange(of: switchDay) { _, _ in last = max(last, minimumLast) }
        .onChange(of: unit) { _, _ in
            if !tablet { strength = ""; nextStrength = "" }
        }
        if limited { PaperFootnote("Der letzte Tag zählt mit.") }
        if changing { PaperFootnote("Nach dem Sichern kannst du beide Abschnitte einzeln bearbeiten.") }
        if tablet && ((!strength.isEmpty && !MedicationUnit.validStrength(strength)) ||
                      (changing && !nextStrength.isEmpty && !MedicationUnit.validStrength(nextStrength))) {
            PaperFootnote("Stärke als positive Zahl eingeben, z. B. 10 oder 2,5.", warning: true)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        snapshot = original
        start = earliest
        switchDay = tomorrowAfterStart
        limited = original?.lastDay != nil
        last = max(original?.lastDay ?? start, start)
        if let original {
            medicationID = original.medicationID
            name = original.name; amount = original.amount; setUnit(original.unit)
            time = Self.date(minute: original.dueMinute ?? original.slot.suggestedMinute)
        } else {
            time = Self.date(minute: MedicationSlot.morning.suggestedMinute)
            if let first = rosie.medicationChoices.first { medicationID = first.id; fill(first.id) }
        }
    }

    private func fill(_ id: String) {
        guard original == nil else { return }
        let defaults = rosie.medicationDefaults(id: id)
        amount = defaults?.amount ?? ""; setUnit(defaults?.unit ?? "")
        changing = false
        nextAmount = ""
    }

    private func setUnit(_ stored: String) {
        strength = MedicationUnit.tabletStrength(stored) ?? ""
        unit = strength.isEmpty ? stored : "Tablette"
    }

    private func storedUnit(_ mg: String) -> String {
        tablet && !mg.isEmpty ? "Tablette à " + mg + " mg" : unit.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        let parts = DayKey.calendar.dateComponents([.hour, .minute], from: time)
        var schedule = MedicationSchedule(
            medicationID: medicationID == Self.newMedication ? UUID().uuidString : medicationID,
            name: resolvedName, amount: amount.trimmingCharacters(in: .whitespacesAndNewlines),
            unit: storedUnit(strength), dueMinute: parts.hour! * 60 + parts.minute!,
            startDate: DayKey.string(start))
        schedule.setLastDay(limited ? last : nil)
        let change = changing ? RosieStore.DoseChange(start: DayKey.string(switchDay),
            amount: nextAmount.trimmingCharacters(in: .whitespacesAndNewlines), unit: storedUnit(nextStrength)) : nil
        let saved = rosie.saveSchedule(schedule, replacing: snapshot, change: change)
        if saved { closeEditor() } else { takeError() }
    }

    private func closeEditor() {
        closing = true
        dismiss()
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
