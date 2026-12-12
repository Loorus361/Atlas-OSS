import Foundation

/// Gemeinsame Regeln der Fütterungsblätter: vorgeschlagene Uhrzeit je
/// Futtertag und Vormerkung, spätester Tag der Datumsauswahl. Reine Berechnung, kein Zustand.
enum FeedingEntryRules {
    /// Jetzt, wenn das zum Futtertag passt (auch nach Mitternacht für gestern); sonst ein echter Nachtrag zur
    /// aktuellen Uhrzeit an jenem Datum. Nie künstlich zurückdatiert.
    static func defaultTime(for key: String, now: Date = .now) -> Date {
        if FeedingDayBoundary.allows(day: key, for: now) { return now }
        guard let date = DayKey.date(key) else { return now }
        let parts = DayKey.calendar.dateComponents([.hour, .minute], from: now)
        return DayKey.calendar.date(bySettingHour: parts.hour!, minute: parts.minute!, second: 0, of: date) ?? date
    }

    /// 13:30 Uhr am Futtertag, solange die Zeit noch bevorsteht. Danach wie bisher eine Stunde voraus.
    static func time(for key: String, scheduled: Bool, now: Date = .now) -> Date {
        if scheduled, let end = FeedingDayBoundary.automaticEnd(of: key) {
            if let date = DayKey.date(key),
               let lunch = DayKey.calendar.date(bySettingHour: 13, minute: 30, second: 0, of: date),
               now < lunch, lunch <= end {
                return lunch
            }
            return min(now.addingTimeInterval(3600), end)
        }
        return defaultTime(for: key, now: now)
    }

    /// Spätester Tag der Datumsauswahl: vorgestern (heute und gestern haben eigene Knöpfe).
    static func olderLimit(yesterday: String) -> Date {
        DayKey.date(FeedingDayBoundary.previous(yesterday)) ?? .now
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
