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

    /// Vormerken: ab jetzt bis zum Ende des automatischen Futtertags. Erfassen: vom Beginn des Futtertags
    /// bis zum Ende des Folgetags, höchstens bis jetzt.
    static func range(dayKey: String, scheduled: Bool, now: Date = .now) -> ClosedRange<Date>? {
        if scheduled {
            guard let end = FeedingDayBoundary.automaticEnd(of: dayKey) else { return nil }
            return now...max(now, end)
        }
        guard let range = FeedingDayBoundary.range(of: dayKey) else { return nil }
        // Älter als gestern: echter Nachtrag, Uhrzeit nur an jenem Datum (Carlos, 03.10.2026).
        let end = FeedingDayBoundary.allows(day: dayKey, for: now) ? range.upperBound
            : DayKey.calendar.date(byAdding: DateComponents(day: 1, second: -1), to: range.lowerBound)!
        return range.lowerBound...max(range.lowerBound, min(end, now))
    }
}
