import SwiftUI
import UIKit

/// Einstellungen der Rosie-Erinnerung im Rosie-Tab (Issue #58), nach dem Muster „Route aufzeichnen“ bei Gassi:
/// Geräteeinstellung, nur auf diesem iPhone gespeichert.
struct RosieReminderSection: View {
    @Environment(RosieReminders.self) private var reminders
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var reminders = reminders
        let settings = reminders.settings
        Section {
            Toggle("Tägliche Erinnerung", isOn: Binding(get: { reminders.settings.isEnabled }, set: { reminders.setEnabled($0) }))
            if settings.isEnabled {
                DatePicker("Uhrzeit", selection: time, displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, DayKey.calendar.timeZone)
                Toggle("Futter", isOn: $reminders.settings.feeding)
                Toggle("Medikamente", isOn: $reminders.settings.medication)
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

    private var time: Binding<Date> {
        Binding(get: {
            DayKey.calendar.date(bySettingHour: reminders.settings.time.hour, minute: reminders.settings.time.minute,
                                 second: 0, of: .now) ?? .now
        }, set: { value in
            let parts = DayKey.calendar.dateComponents([.hour, .minute], from: value)
            reminders.settings.time = ReminderTime(hour: parts.hour ?? 20, minute: parts.minute ?? 0)
        })
    }

    private func footer(_ settings: RosieReminderSettings) -> String {
        if reminders.center.permission == .denied { return "Mitteilungen für Atlas sind ausgeschaltet." }
        if !settings.feeding && !settings.medication { return "Futter oder Medikamente auswählen." }
        let what = settings.feeding && settings.medication ? "Futter oder Medikamente" : settings.feeding ? "Futter" : "Medikamente"
        var text = "Täglich um \(settings.time.text) Uhr, wenn noch \(what) offen \(settings.feeding && settings.medication ? "sind" : "ist"). Nur auf diesem iPhone."
        if reminders.isCheckInstance { text += " Prüfdaten." }
        return text
    }
}
