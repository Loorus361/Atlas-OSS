import Foundation

/// Eine Aktion ist an genau den angezeigten Stand und dessen laufende Runde gebunden.
public enum GassiActionGate {
    public static func accepts(token: UUID, currentToken: UUID, walkID: UUID?, runningID: UUID?) -> Bool {
        token == currentToken && walkID == runningID
    }
}

public struct GassiActivityThrottle: Sendable {
    public static let interval: TimeInterval = 10
    private var lastSentAt: Date?
    public init() {}
    public func delay(at now: Date) -> TimeInterval {
        guard let lastSentAt else { return 0 }
        return max(0, Self.interval - now.timeIntervalSince(lastSentAt))
    }
    public mutating func sent(at now: Date) { lastSentAt = now }
}
