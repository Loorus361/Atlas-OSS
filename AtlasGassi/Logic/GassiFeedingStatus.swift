import Foundation

/// Fütterung vor einer Runde, zur Anzeigezeit aus den erfassten Fütterungen abgeleitet und nie gespeichert (Issue #15).
/// Gelöschte oder korrigierte Fütterungen wirken so sofort; das historische Feld `GassiWalk.foodBefore` bleibt davon
/// unberührt. Die Gassi-Logik kennt nur Zeitpunkte, nicht den Rosie-Speicher.
public enum GassiFeedingStatus: Equatable, Sendable {
    /// Letzte Fütterung höchstens `GassiFeedingStatus.window` vor dem Start (Start eingeschlossen).
    case fed(at: Date, beforeStart: TimeInterval)
    /// Fütterungen reichen bis vor den Start zurück, im Fenster davor ist aber keine erfasst.
    case noneInWindow
    /// Keine Fütterungsdaten (Speicher nicht lesbar) oder keine erfasste Fütterung bis zum Start: unbekannt, nicht „nein“.
    case unknown

    /// Sinnvoller Rückblick: Eine ältere Fütterung sagt über die Runde nichts mehr aus.
    public static let window: TimeInterval = 24 * 60 * 60

    /// `feedings`: Zeitpunkte tatsächlich gegebener Fütterungen (ohne Löschvermerke), `nil` = nicht lesbar.
    /// Reiner Zeitpunktvergleich, deshalb ohne Tagesgrenzen- oder Zeitzonenabhängigkeit.
    public static func derive(start: Date, feedings: [Date]?, window: TimeInterval = window) -> GassiFeedingStatus {
        guard let feedings, start.timeIntervalSince1970.isFinite else { return .unknown }
        let before = feedings.filter { $0.timeIntervalSince1970.isFinite && $0 <= start }
        guard let last = before.max() else { return .unknown }
        let interval = start.timeIntervalSince(last)
        return interval <= window ? .fed(at: last, beforeStart: interval) : .noneInWindow
    }
}
