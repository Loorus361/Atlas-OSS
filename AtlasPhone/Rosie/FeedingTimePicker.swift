import SwiftUI

/// Uhrzeiten beziehen sich wie alle Fütterungstage auf Berlin, auch auf Reisen. Reicht der erlaubte Bereich
/// über Mitternacht (Futtertag bis 04:00 am Folgetag, Issue #61), ist auch das Datum wählbar.
struct FeedingTimePicker: View {
    @Binding var time: Date
    let scheduled: Bool
    let dayKey: String

    var body: some View {
        if let range = Self.range(dayKey: dayKey, scheduled: scheduled) {
            let multiDay = DayKey.string(range.lowerBound) != DayKey.string(range.upperBound)
            DatePicker(multiDay ? "Zeitpunkt" : "Uhrzeit", selection: $time, in: range,
                       displayedComponents: multiDay ? [.date, .hourAndMinute] : .hourAndMinute)
                .environment(\.timeZone, DayKey.calendar.timeZone)
        }
    }

    static func range(dayKey: String, scheduled: Bool, now: Date = .now) -> ClosedRange<Date>? {
        FeedingEntryRules.range(dayKey: dayKey, scheduled: scheduled, now: now)
    }
}
