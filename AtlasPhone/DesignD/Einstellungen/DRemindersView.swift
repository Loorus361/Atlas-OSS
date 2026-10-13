import SwiftUI
import UIKit

/// Alle Erinnerungen dieses iPhones an einer Stelle (Einstellungen → Erinnerungen): Rosie (tägliche Uhrzeiten für
/// Futter und Medikamente) und Routinen aus Privat (je Routine eine Uhrzeit, nur wenn fällig).
struct DRemindersView: View {
    @Environment(RosieReminders.self) private var reminders
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let settings = reminders.settings
        let sorted = settings.reminders.sorted { ($0.time.hour, $0.time.minute) < ($1.time.hour, $1.time.minute) }
        List {
            if reminders.center.permission == .denied {
                Section {
                    Link(destination: URL(string: UIApplication.openNotificationSettingsURLString)!) {
                        Label("Mitteilungen in den Einstellungen erlauben", systemImage: "bell.slash")
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minHeight: 44)
                    }
                } footer: {
                    Text("Mitteilungen für Atlas sind ausgeschaltet; es wird nichts zugestellt.")
                }
                .listRowBackground(Paper.card)
            }
            Section {
                Toggle("Futter und Medikamente", isOn: Binding(
                    get: { reminders.settings.isEnabled },
                    set: { reminders.setEnabled($0) }
                ))
                .tint(Paper.running).frame(minHeight: 44)
                if settings.isEnabled {
                    ForEach(sorted) { reminder in
                        NavigationLink { DReminderEditorView(id: reminder.id) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(reminder.time.text) Uhr").monospacedDigit()
                                Text(reminder.options.summary)
                                    .font(.subheadline).foregroundStyle(Paper.secondary)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minHeight: 44, alignment: .leading)
                        }
                        .swipeActions {
                            Button("Löschen", systemImage: "trash", role: .destructive) {
                                reminders.removeReminder(id: reminder.id)
                            }
                            .tint(Paper.overdue)
                        }
                    }
                    if settings.reminders.count < RosieReminders.maximumCount {
                        Button { reminders.addReminder() } label: {
                            Label("Erinnerung hinzufügen", systemImage: "plus")
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(minHeight: 44)
                        }
                    }
                }
            } header: {
                Text("Rosie")
            } footer: {
                if settings.isEnabled {
                    Text(footer(settings)).font(.footnote).foregroundStyle(Paper.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .listRowBackground(Paper.card)
            DRoutineRemindersSection()
            DHealthRemindersSection()
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Paper.background)
        .foregroundStyle(Paper.ink)
        .tint(Paper.ink)
        .navigationTitle("Erinnerungen")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) {
            if scenePhase == .active { await reminders.center.refreshPermission() }
        }
    }

    private func footer(_ settings: RosieReminderSettings) -> String {
        if !settings.reminders.contains(where: { $0.options.isActive }) { return "Keine Erinnerung mit Futter oder Medikamenten." }
        var text = "Meldung nur, wenn zur Uhrzeit noch etwas offen ist. Nur auf diesem iPhone."
        if reminders.isCheckInstance { text += " Prüfdaten." }
        return text
    }
}

/// Routinen aus Privat: je Routine Schalter und Uhrzeit. Meldung nur, wenn sie an dem Tag fällig und zur Uhrzeit noch
/// nicht eingetragen ist (`PrivateReminderCheck`).
struct DRoutineRemindersSection: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(PrivateReminders.self) private var reminders

    var body: some View {
        Section {
            ForEach(personal.activeTrackers) { tracker in
                row(.tracker(tracker.id), title: tracker.title)
            }
            row(.weight, title: "Wiegen")
        } header: {
            Text("Routinen")
        } footer: {
            Text("Meldung nur an Tagen, an denen die Routine fällig und zur Uhrzeit noch nicht eingetragen ist; ohne Rhythmus täglich. Höchstens \(PrivateReminders.maximumCount) gleichzeitig. Nur auf diesem iPhone." + (reminders.isCheckInstance ? " Prüfdaten." : ""))
                .font(.footnote).foregroundStyle(Paper.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .listRowBackground(Paper.card)
    }

    private func row(_ subject: PrivateRoutineSubject, title: String) -> some View {
        let time = reminders.time(for: subject)
        let rule = personal.routine(for: subject).map { RhythmText.rule($0.rhythm) } ?? "ohne Rhythmus"
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Paper.ink)
                Text(rule).font(.footnote).foregroundStyle(Paper.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let time {
                DatePicker("Uhrzeit \(title)", selection: dateBinding(time, subject), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .environment(\.timeZone, PrivateDay.calendar.timeZone)
            }
            Toggle("Erinnerung \(title)", isOn: Binding(
                get: { reminders.time(for: subject) != nil },
                set: { reminders.setTime($0 ? ReminderTime(hour: 20, minute: 0) : nil, for: subject) }
            ))
            .labelsHidden()
            .tint(Paper.running)
            // Weitere erst nach dem Ausschalten einer anderen (Grenze des Mitteilungslimits).
            .disabled(time == nil && !reminders.canEnableMore)
        }
        .frame(minHeight: 52)
    }

    private func dateBinding(_ time: ReminderTime, _ subject: PrivateRoutineSubject) -> Binding<Date> {
        Binding(get: {
            PrivateDay.calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: .now) ?? .now
        }, set: { date in
            let parts = PrivateDay.calendar.dateComponents([.hour, .minute], from: date)
            reminders.setTime(ReminderTime(hour: parts.hour ?? 20, minute: parts.minute ?? 0), for: subject)
        })
    }
}

/// Gesundheit: eine tägliche Uhrzeit; Meldung nur an Tagen mit Fälligem (#82).
struct DHealthRemindersSection: View {
    @Environment(HealthReminders.self) private var reminders

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Text("Fälliges").frame(maxWidth: .infinity, alignment: .leading)
                if let time = reminders.time {
                    DatePicker("Uhrzeit Gesundheit", selection: Binding(get: {
                        HealthDay.calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: .now) ?? .now
                    }, set: { date in
                        let parts = HealthDay.calendar.dateComponents([.hour, .minute], from: date)
                        reminders.setTime(ReminderTime(hour: parts.hour ?? 9, minute: parts.minute ?? 0))
                    }), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .environment(\.timeZone, HealthDay.calendar.timeZone)
                }
                Toggle("Erinnerung Gesundheit", isOn: Binding(
                    get: { reminders.time != nil },
                    set: { reminders.setTime($0 ? ReminderTime(hour: 9, minute: 0) : nil) }
                ))
                .labelsHidden().tint(Paper.running)
            }
            .frame(minHeight: 52)
        } header: {
            Text("Gesundheit")
        } footer: {
            Text("Meldung nur an Tagen mit Fälligem: Zahlungsfrist, Ergänzung nachreichen, Antragsfrist, Bescheid seit 6 Wochen offen, Beitragsrückerstattung prüfen. Nur auf diesem iPhone." + (reminders.isCheckInstance ? " Prüfdaten." : ""))
                .font(.footnote).foregroundStyle(Paper.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .listRowBackground(Paper.card)
    }
}

/// Bearbeitet genau die Erinnerung mit der stabilen Kennung, auch nach Umsortieren.
struct DReminderEditorView: View {
    let id: String
    @Environment(RosieReminders.self) private var reminders
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Uhrzeit")
                    DatePicker("Uhrzeit", selection: time, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        .environment(\.timeZone, DayKey.calendar.timeZone)
                        .monospacedDigit()
                }
                .frame(minHeight: 44)
                Toggle("Futter", isOn: value(\.options.feeding, fallback: false))
                    .tint(Paper.running).frame(minHeight: 44)
                Toggle("Medikamente", isOn: value(\.options.medication, fallback: false))
                    .tint(Paper.running).frame(minHeight: 44)
            } footer: {
                Text("Futter: offene Mahlzeiten des Futtertags. Medikamente: bis zu dieser Uhrzeit fällige, nicht gegebene Gaben.")
                    .font(.footnote).foregroundStyle(Paper.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .listRowBackground(Paper.card)
            Section {
                Button(role: .destructive) {
                    reminders.removeReminder(id: id)
                    dismiss()
                } label: {
                    Text("Erinnerung löschen")
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44, alignment: .leading)
                }
                .foregroundStyle(Paper.overdue).tint(Paper.overdue)
            }
            .listRowBackground(Paper.card)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Paper.background)
        .foregroundStyle(Paper.ink)
        .tint(Paper.ink)
        .navigationTitle("Erinnerung")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Über die Kennung statt über einen dauerhaft gespeicherten Listenindex schreiben.
    private func value<Value>(_ keyPath: WritableKeyPath<RosieReminder, Value>, fallback: Value) -> Binding<Value> {
        Binding(get: { reminders.settings.reminders.first { $0.id == id }?[keyPath: keyPath] ?? fallback },
                set: { newValue in
                    guard let index = reminders.settings.reminders.firstIndex(where: { $0.id == id }) else { return }
                    reminders.settings.reminders[index][keyPath: keyPath] = newValue
                })
    }

    private var time: Binding<Date> {
        let current = value(\.time, fallback: ReminderTime(hour: 20, minute: 0))
        return Binding(get: {
            DayKey.calendar.date(bySettingHour: current.wrappedValue.hour, minute: current.wrappedValue.minute,
                                 second: 0, of: .now) ?? .now
        }, set: { date in
            let parts = DayKey.calendar.dateComponents([.hour, .minute], from: date)
            current.wrappedValue = ReminderTime(hour: parts.hour ?? 20, minute: parts.minute ?? 0)
        })
    }
}
