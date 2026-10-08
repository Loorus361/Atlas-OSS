#if ATLAS_BETA
import SwiftUI
import UIKit

/// Tägliche Rosie-Erinnerungen dieses iPhones als eigene Papier-Seite.
struct DRemindersView: View {
    @Environment(RosieReminders.self) private var reminders
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let settings = reminders.settings
        let sorted = settings.reminders.sorted { ($0.time.hour, $0.time.minute) < ($1.time.hour, $1.time.minute) }
        List {
            Section {
                Toggle("Tägliche Erinnerungen", isOn: Binding(
                    get: { reminders.settings.isEnabled },
                    set: { reminders.setEnabled($0) }
                ))
                .tint(Paper.running).frame(minHeight: 44)
                if settings.isEnabled {
                    ForEach(sorted) { reminder in
                        NavigationLink { DReminderEditorView(id: reminder.id) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(reminder.time.text) Uhr").monospacedDigit()
                                Text(RosieReminderSection.topics(reminder.options))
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
                    if reminders.center.permission == .denied {
                        Link(destination: URL(string: UIApplication.openNotificationSettingsURLString)!) {
                            Label("Mitteilungen in den Einstellungen erlauben", systemImage: "bell.slash")
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(minHeight: 44)
                        }
                    }
                }
            } footer: {
                if settings.isEnabled {
                    Text(footer(settings)).font(.footnote).foregroundStyle(Paper.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .listRowBackground(Paper.card)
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
        if reminders.center.permission == .denied { return "Mitteilungen für Atlas sind ausgeschaltet." }
        if !settings.reminders.contains(where: { $0.options.isActive }) { return "Keine Erinnerung mit Futter oder Medikamenten." }
        var text = "Meldung nur, wenn zur Uhrzeit noch etwas offen ist. Nur auf diesem iPhone."
        if reminders.isCheckInstance { text += " Prüfdaten." }
        return text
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

#endif
