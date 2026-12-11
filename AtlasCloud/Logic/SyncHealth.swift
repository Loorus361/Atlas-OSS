import Foundation

struct SyncSnapshot: Equatable, Sendable {
    enum Connection: Equatable, Sendable {
        case starting, signedOut, otherAccount, quotaExceeded, reachable, offline, failing(since: Date)
    }
    var connection: Connection = .starting
    var lastSuccess: Date?
    /// Unbekannt, wenn ein Speicher fehlt oder sich nicht lesen lässt.
    var pending: Int?
    var pendingText: String { pending.map(String.init) ?? "Unbekannt" }
}

enum SyncHealth: Equatable, Sendable {
    case good, attention, problem

    static let freshness: TimeInterval = 3 * 60
    static let failureTolerance: TimeInterval = 10 * 60

    static func evaluate(_ s: SyncSnapshot, now: Date) -> SyncHealth {
        switch s.connection {
        case .signedOut, .otherAccount, .quotaExceeded: return .problem
        case .failing(let since) where now.timeIntervalSince(since) >= failureTolerance: return .problem
        default: break
        }
        guard s.connection == .reachable, s.pending == 0,
              let last = s.lastSuccess, now.timeIntervalSince(last) < freshness else { return .attention }
        return .good
    }

    static func label(_ s: SyncSnapshot, now: Date) -> String {
        switch s.connection {
        case .starting: return "Wird geprüft"
        case .signedOut: return "Nicht bei iCloud angemeldet"
        case .otherAccount: return "Anderes iCloud-Konto"
        case .quotaExceeded: return "iCloud-Speicher voll"
        case .offline:
            if let count = s.pending, count > 0 { return "Offline · \(count) ausstehend" }
            return "Offline"
        case .failing: return "Abgleich gestört"
        case .reachable:
            if let count = s.pending, count > 0 { return "\(count) ausstehend" }
            return evaluate(s, now: now) == .good ? "Abgeglichen" : "Wird geprüft"
        }
    }
}
