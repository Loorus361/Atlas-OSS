import Foundation
import ActivityKit

enum GassiGPSState: String, Codable, Hashable, Sendable {
    case off, waiting, recording, denied, interrupted
    var title: String {
        switch self {
        case .off: "GPS aus"
        case .waiting: "GPS wird bestimmt …"
        case .recording: "GPS zeichnet auf"
        case .denied: "Kein Standortzugriff"
        case .interrupted: "GPS unterbrochen"
        }
    }
}

struct GassiActivityAttributes: ActivityAttributes, Sendable {
    let walkID: UUID
    let sessionID: UUID
    struct ContentState: Codable, Hashable, Sendable {
        var startedAt: Date
        var isPaused: Bool
        var distanceMeters: Double?
        var gps: GassiGPSState
        var actionToken: UUID
        /// Uhr der aktiven Zeit: Start ohne abgeschlossene Pausen und Beginn der offenen Pause. Optional, damit ein
        /// Anzeigestand aus einer älteren App-Fassung lesbar bleibt (dann Gesamtzeit ab `startedAt`).
        var activeClockStart: Date? = nil
        var pausedAt: Date? = nil
    }
}
