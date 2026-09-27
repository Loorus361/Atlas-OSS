import Foundation

/// Anzeigeformate für Gassirunden (deutsch, ohne erfundene Nullwerte); gemeinsam für iPhone und Mac.
enum GassiText {
    private static let german = Locale(identifier: "de_DE")

    /// „34 min“, „1 Std. 5 min“; unter einer Minute „< 1 min“.
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((max(0, seconds) / 60).rounded(.down))
        if minutes < 1 { return "< 1 min" }
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) Std." : "\(hours) Std. \(rest) min"
    }

    /// Laufende Zeit wie eine Uhr: „17:24“ bzw. „1:05:12“.
    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// Unter 1.000 m ganze Meter („740 m“), sonst Kilometer mit zwei Nachkommastellen („1,24 km“);
    /// ohne brauchbare Strecke (fehlend, ungültig, negativ) „–“. Die Grenze gilt nach dem Runden: 999,6 m ergibt „1,00 km“, nicht „1000 m“.
    static func distance(_ meters: Double?) -> String {
        guard let meters, meters.isFinite, meters >= 0 else { return "–" }
        let wholeMeters = meters.rounded()
        if wholeMeters < 1000 { return "\(Int(wholeMeters)) m" }
        return (meters / 1000).formatted(.number.locale(german).precision(.fractionLength(2))) + " km"
    }

    /// Minuten je Kilometer aus der Zeit ohne manuelle Pausen: „15:40 /km“.
    static func pace(seconds: TimeInterval, meters: Double?) -> String {
        guard let meters, meters >= 50, seconds > 0 else { return "–" }
        let perKm = Int((seconds / (meters / 1000)).rounded())
        guard perKm < 6000 else { return "–" }
        return String(format: "%d:%02d /km", perKm / 60, perKm % 60)
    }

    /// Bewertung 1–7 ohne Rundung historischer Dezimalwerte.
    static func score(_ value: Double?) -> String {
        guard let value else { return "–" }
        return value.formatted(.number.locale(german).precision(.fractionLength(0...8)))
    }

    static func yesNo(_ value: Bool?) -> String {
        switch value { case true?: "Ja"; case false?: "Nein"; case nil: "–" }
    }

    /// Abgeleitete letzte Fütterung vor dem Start: „07:30 · 45 min vor Start“; unbekannt „–“, nie „keine“.
    /// `calendar` bestimmt die Uhrzeit (Europe/Berlin wie die übrige App).
    static func feeding(_ status: GassiFeedingStatus, calendar: Calendar) -> String {
        switch status {
        case .fed(let date, let interval):
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0) + " · \(duration(interval)) vor Start"
        case .noneInWindow: return "Keine in 24 Std. davor"
        case .unknown: return "–"
        }
    }
}
