import SwiftUI

/// Pflegeaufgabe anlegen oder bearbeiten: Name, Rhythmus (Intervall oder Wochentage), Starttag, Wiegen.
/// Eine Regeländerung wirkt ab der letzten Erledigung; die Historie bleibt unverändert.
struct CareTaskForm: View {
    @Environment(CareModel.self) private var care
    @Environment(\.dismiss) private var dismiss
    let editing: CareTask?

    private enum Rhythm: String, CaseIterable, Identifiable {
        case daily = "Täglich", weekly = "Wöchentlich", monthly = "Monatlich", custom = "Alle …", weekdays = "An Wochentagen"
        var id: Self { self }
    }
    @State private var title = ""
    @State private var rhythm = Rhythm.daily
    @State private var count = 2
    @State private var unit = CareIntervalUnit.week
    @State private var weekdays: Set<CareWeekday> = []
    @State private var start = Date.now
    @State private var recordsWeight = false
    @State private var note = ""
    @State private var validation: String?
    /// Stand beim Öffnen; Grundlage für die Konfliktprüfung beim Sichern.
    @State private var original: CareTask?

    private static let weekdayNames = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]

    var body: some View {
        FormSheet(title: editing == nil ? "Pflegeaufgabe anlegen" : "Pflegeaufgabe bearbeiten",
                  subtitle: editing?.title, height: 430, validation: validation, primaryTitle: "Sichern",
                  primaryDisabled: title.trimmingCharacters(in: .whitespaces).isEmpty || (rhythm == .weekdays && weekdays.isEmpty),
                  note: editing == nil ? nil : "Änderungen gelten ab der letzten Erledigung.", primary: save) {
            Section {
                TextField("Name", text: $title, prompt: Text("z. B. Krallen schneiden"))
                Picker("Rhythmus", selection: $rhythm) {
                    ForEach(Rhythm.allCases) { Text($0.rawValue).tag($0) }
                }
                if rhythm == .custom {
                    HStack {
                        Stepper(value: $count, in: 1...365) {
                            Text("Alle \(count)")
                        }
                        Picker("Einheit", selection: $unit) {
                            Text(count == 1 ? "Tag" : "Tage").tag(CareIntervalUnit.day)
                            Text(count == 1 ? "Woche" : "Wochen").tag(CareIntervalUnit.week)
                            Text(count == 1 ? "Monat" : "Monate").tag(CareIntervalUnit.month)
                        }
                        .labelsHidden().fixedSize()
                    }
                }
                if rhythm == .weekdays {
                    LabeledContent("Tage") {
                        HStack(spacing: 4) {
                            ForEach(CareWeekday.allCases, id: \.self) { day in
                                Toggle(Self.weekdayNames[day.rawValue - 1], isOn: Binding(
                                    get: { weekdays.contains(day) },
                                    set: { if $0 { weekdays.insert(day) } else { weekdays.remove(day) } }))
                                    .toggleStyle(.button)
                            }
                        }
                    }
                }
                LabeledContent("Ab") { AtlasDateButton(date: $start) }
            }
            Section {
                Toggle("Wiegen", isOn: $recordsWeight)
                TextField("Notiz", text: $note, prompt: Text("Optional"))
            } footer: {
                Text("Wiegen: Abhaken öffnet die Gewichtseingabe, jedes eingetragene Gewicht hakt die Aufgabe ab.")
                    .foregroundStyle(Palette.muted)
            }
        }
        .onAppear(perform: load)
    }

    private var schedule: CareSchedule {
        switch rhythm {
        case .daily: .interval(count: 1, unit: .day)
        case .weekly: .interval(count: 1, unit: .week)
        case .monthly: .interval(count: 1, unit: .month)
        case .custom: .interval(count: count, unit: unit)
        case .weekdays: .weekdays(weekdays)
        }
    }

    private func load() {
        guard let editing, original == nil else { return }
        original = editing
        title = editing.title
        recordsWeight = editing.recordsWeight
        note = editing.note ?? ""
        start = (try? CareDay.date(editing.startDay)) ?? .now
        switch editing.schedule {
        case .interval(1, .day): rhythm = .daily
        case .interval(1, .week): rhythm = .weekly
        case .interval(1, .month): rhythm = .monthly
        case .interval(let c, let u): rhythm = .custom; count = c; unit = u
        case .weekdays(let days): rhythm = .weekdays; weekdays = days
        }
    }

    private func save() {
        // Inzwischen anderswo geändert (anderes Gerät, Abgleich): nicht still mit dem alten Stand überschreiben.
        if let original, let current = care.tasks.first(where: { $0.id == original.id })?.task, current != original {
            validation = "Die Aufgabe wurde inzwischen geändert. Bitte schließen und erneut öffnen."
            return
        }
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var task = original ?? CareTask(title: "", schedule: schedule, startDay: CareDay.string(start))
        task.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        task.schedule = schedule
        task.startDay = CareDay.string(start)
        task.recordsWeight = recordsWeight
        task.note = cleanNote.isEmpty ? nil : cleanNote
        do { try care.saveTask(task); dismiss() } catch { validation = error.localizedDescription }
    }
}
