import SwiftUI
import UIKit

/// Einstellungen der Rosie-Erinnerungen im Rosie-Tab (Issue #58), nach dem Muster „Route aufzeichnen“ bei Gassi:
/// Geräteeinstellung, nur auf diesem iPhone gespeichert. Mehrere Uhrzeiten, je mit eigener Auswahl Futter und
/// Medikamente (Carlos, 05.10.2026); Bearbeiten auf einer eigenen Seite wie in der Uhr-App.
struct RosieReminderSection: View {
    @Environment(RosieReminders.self) private var reminders
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let settings = reminders.settings
        Section {
            Toggle("Tägliche Erinnerungen", isOn: Binding(get: { reminders.settings.isEnabled }, set: { reminders.setEnabled($0) }))
            if settings.isEnabled {
                ForEach(sorted) { reminder in
                    NavigationLink { RosieReminderEditor(id: reminder.id) } label: {
                        LabeledContent {
                            Text(Self.topics(reminder.options))
                        } label: {
                            Text("\(reminder.time.text) Uhr").monospacedDigit()
                        }
                    }
                }
                .onDelete { offsets in
                    let ids = offsets.map { sorted[$0].id }
                    for id in ids { reminders.removeReminder(id: id) }
                }
                if settings.reminders.count < RosieReminders.maximumCount {
                    Button("Erinnerung hinzufügen", systemImage: "plus") { reminders.addReminder() }
                }
                if reminders.center.permission == .denied {
                    Link(destination: URL(string: UIApplication.openNotificationSettingsURLString)!) {
                        Label("Mitteilungen in den Einstellungen erlauben", systemImage: "bell.slash")
                    }
                }
            }
        } header: {
            Label("Erinnerung", systemImage: "bell")
        } footer: {
            if settings.isEnabled { Text(footer(settings)) }
        }
        // Berechtigung kann sich in den Systemeinstellungen ändern.
        .task(id: scenePhase) { if scenePhase == .active { await reminders.center.refreshPermission() } }
    }

    /// Nach Uhrzeit, unabhängig von der Reihenfolge des Anlegens.
    private var sorted: [RosieReminder] {
        reminders.settings.reminders.sorted { ($0.time.hour, $0.time.minute) < ($1.time.hour, $1.time.minute) }
    }

    static func topics(_ options: RosieReminderTopics) -> String {
        switch (options.feeding, options.medication) {
        case (true, true): "Futter und Medikamente"
        case (true, false): "Futter"
        case (false, true): "Medikamente"
        case (false, false): "Aus"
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

/// Eine Erinnerung bearbeiten: Uhrzeit, Futter, Medikamente, Löschen.
private struct RosieReminderEditor: View {
    let id: String
    @Environment(RosieReminders.self) private var reminders
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                DatePicker("Uhrzeit", selection: time, displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, DayKey.calendar.timeZone)
                Toggle("Futter", isOn: value(\.options.feeding, fallback: false))
                Toggle("Medikamente", isOn: value(\.options.medication, fallback: false))
            } footer: {
                Text("Futter: offene Mahlzeiten des Futtertags. Medikamente: bis zu dieser Uhrzeit fällige, nicht gegebene Gaben.")
            }
            Section {
                Button("Erinnerung löschen", role: .destructive) {
                    reminders.removeReminder(id: id)
                    dismiss()
                }
            }
        }
        .navigationTitle("Erinnerung")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Über die stabile Kennung statt über einen Index, damit Sortieren oder Löschen nichts verwechselt.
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
