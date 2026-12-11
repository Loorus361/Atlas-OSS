import SwiftUI

/// Bestehende Pflege-Datensätze weiterverwenden; die gemeinsame Routinen-Migration (#83) bleibt unabhängig.
struct DCareTaskForm: View {
    @Environment(CareModel.self) private var care
    @Environment(\.dismiss) private var dismiss
    let original: CareTask?
    @State private var title = ""
    @State private var count = 1
    @State private var unit = CareIntervalUnit.day
    @State private var usesWeekdays = false
    @State private var weekdays: Set<CareWeekday> = []
    @State private var start = Date.now
    @State private var recordsWeight = false
    @State private var paused = false
    @State private var note = ""
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        PaperSheet(kicker: "Rosie · Pflege", title: original == nil ? "Aufgabe anlegen" : "Aufgabe bearbeiten", closeLabel: "Abbrechen") {
            PaperGroup {
                TextField("Name", text: $title).padding(16)
                PaperFieldRow("Rhythmus") {
                    Picker("Rhythmus", selection: $usesWeekdays) { Text("Intervall").tag(false); Text("Wochentage").tag(true) }.labelsHidden()
                }
                if usesWeekdays {
                    ForEach(CareWeekday.allCases, id: \.self) { day in
                        Toggle(RhythmText.shortName(day), isOn: Binding(get: { weekdays.contains(day) }, set: {
                            if $0 { weekdays.insert(day) } else { weekdays.remove(day) }
                        })).padding(.horizontal, 16).frame(minHeight: 44)
                    }
                } else {
                    PaperFieldRow("Alle") { Stepper("\(count)", value: $count, in: 1...365) }
                    PaperFieldRow("Einheit") {
                        Picker("Einheit", selection: $unit) {
                            Text("Tage").tag(CareIntervalUnit.day); Text("Wochen").tag(CareIntervalUnit.week); Text("Monate").tag(CareIntervalUnit.month)
                        }.labelsHidden()
                    }
                }
                PaperFieldRow("Ab") { DatePicker("Ab", selection: $start, displayedComponents: .date).labelsHidden() }
                Toggle("Wiegen", isOn: $recordsWeight).padding(16)
                Toggle("Pausiert", isOn: $paused).padding(16)
                TextField("Notiz", text: $note, axis: .vertical).lineLimit(2...6).padding(16)
            }
            PaperFootnote("Änderungen gelten ab der letzten Erledigung. Frühere Einträge bleiben erhalten. Wiegen öffnet die Gewichtseingabe.")
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: care.store == nil || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (usesWeekdays && weekdays.isEmpty)) { save() }
        }
        .presentationDetents([.large])
        .environment(\.timeZone, CareDay.calendar.timeZone)
        .saveErrorAlert($error)
        .onAppear {
            guard !loaded else { return }; loaded = true
            guard let original else { return }
            title = original.title; start = (try? CareDay.date(original.startDay)) ?? .now
            recordsWeight = original.recordsWeight; note = original.note ?? ""; paused = original.pausedAt != nil
            switch original.schedule {
            case .interval(let n, let u): count = n; unit = u
            case .weekdays(let days): usesWeekdays = true; weekdays = days
            }
        }
    }

    private func save() {
        let schedule: CareSchedule = usesWeekdays ? .weekdays(weekdays) : .interval(count: count, unit: unit)
        var task = original ?? CareTask(title: "", schedule: schedule, startDay: CareDay.string(start))
        task.title = title.trimmingCharacters(in: .whitespacesAndNewlines); task.schedule = schedule
        task.startDay = CareDay.string(start); task.recordsWeight = recordsWeight
        task.pausedAt = paused ? original?.pausedAt ?? .now : nil
        task.note = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note.trimmingCharacters(in: .whitespacesAndNewlines)
        do { try care.saveTask(task, expected: original); dismiss() } catch { self.error = error.localizedDescription }
    }
}
