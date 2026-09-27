import Foundation

// Getrennt von GassiText.swift, weil die Widgets nur jene Datei einbinden und GassiFeedingStatus nicht kennen.
extension GassiText {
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
