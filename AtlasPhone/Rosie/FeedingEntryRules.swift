import Foundation

/// Gemeinsame Regeln der Fütterungsblätter (bisherige Oberfläche und Entwurf D, #79): vorgeschlagene Uhrzeit je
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

    /// Uhrzeit nach dem Umschalten zwischen „Jetzt“ und „Automatisch um …“: Vormerkung in einer Stunde, höchstens bis
    /// zum Ende des automatischen Futtertags; sonst wie `defaultTime`.
    static func time(for key: String, scheduled: Bool, now: Date = .now) -> Date {
        if scheduled, let end = FeedingDayBoundary.automaticEnd(of: key) {
            return min(now.addingTimeInterval(3600), end)
        }
        return defaultTime(for: key, now: now)
    }

    /// Spätester Tag der Datumsauswahl: vorgestern (heute und gestern haben eigene Knöpfe).
    static func olderLimit(yesterday: String) -> Date {
        DayKey.date(FeedingDayBoundary.previous(yesterday)) ?? .now
    }
}
