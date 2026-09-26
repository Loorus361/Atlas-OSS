import Foundation

/// Bewertung des Abgleichs für die kleine Statusanzeige (docs/SYNC.md, „Status und Bedienung“).
public struct SyncSnapshot: Equatable, Sendable {
    public enum Connection: Equatable, Sendable {
        case notConfigured, signedOut, reachable, offline, failing(since: Date)
    }
    public var connection: Connection
    /// Letzter vollständig erfolgreicher Abgleich (Hochladen und Lesen des Serverstands).
    public var lastSuccess: Date?
    public var pending: Int
    public var conflicts: Int

    public init(connection: Connection, lastSuccess: Date?, pending: Int, conflicts: Int) {
        self.connection = connection; self.lastSuccess = lastSuccess; self.pending = pending; self.conflicts = conflicts
    }
}

public enum SyncHealth: Equatable, Sendable {
    case good, attention, problem

    /// Grün nur bei ausreichend aktueller Bestätigung ohne Ausstehendes und ohne Konflikte.
    /// Eine leere Versandliste allein genügt nicht.
    public static let freshness: TimeInterval = 3 * 60
    /// Ab dieser Dauer wird ein anhaltender Fehler rot.
    public static let failureTolerance: TimeInterval = 10 * 60

    public static func evaluate(_ s: SyncSnapshot, now: Date) -> SyncHealth {
        switch s.connection {
        case .notConfigured, .signedOut:
            return .problem
        case .failing(let since) where now.timeIntervalSince(since) >= failureTolerance:
            return .problem
        default:
            break
        }
        guard s.connection == .reachable, s.pending == 0, s.conflicts == 0,
              let last = s.lastSuccess, now.timeIntervalSince(last) < freshness else { return .attention }
        return .good
    }

    /// Kurzer sachlicher Text neben dem Farbpunkt.
    public static func label(_ s: SyncSnapshot, now: Date) -> String {
        if s.conflicts > 0 { return s.conflicts == 1 ? "1 Konflikt" : "\(s.conflicts) Konflikte" }
        switch s.connection {
        case .notConfigured: return "Nur lokal"
        case .signedOut: return "Nicht angemeldet"
        case .offline: return s.pending > 0 ? "Offline · \(s.pending) ausstehend" : "Offline"
        case .failing: return "Abgleich gestört"
        case .reachable: break
        }
        if s.pending > 0 { return "\(s.pending) ausstehend" }
        guard let last = s.lastSuccess, now.timeIntervalSince(last) < freshness else { return "Wird geprüft" }
        return "Abgeglichen"
    }
}
