import Foundation

/// Herkunft einer Runde (Issue #62). `nil` heißt nicht erfasst: Runden von vor diesem Kennzeichen oder von älteren
/// App-Ständen. Fehlend wird nie als „aufgezeichnet“ gedeutet.
public enum GassiEntryKind: String, Codable, Sendable {
    /// In Atlas gestartet und beendet.
    case live
    /// Nachträglich erfasst.
    case manual
}

/// Herkunft der Routenpunkte (Issue #62). `nil` heißt nicht erfasst (ältere Runden) oder keine Route.
public enum GassiRouteSource: String, Codable, Sendable {
    /// GPS-Aufzeichnung, unverändert.
    case gps
    /// Auf der Karte nachgezeichnet; Zeiten der Punkte gleichmäßig über die Runde verteilt, keine Messung.
    case drawn
    /// GPS-Aufzeichnung, auf der Karte korrigiert (#70).
    case corrected
}

public enum GassiCheckpoint: String, Codable, CaseIterable, Sendable {
    case ok
    case hesitant = "zögerlich"
    case no = "nein"

    // Historische Speichertokens bleiben unverändert.
    public var displayName: String {
        switch self {
        case .ok: "OK"
        case .hesitant: "Zögerlich"
        case .no: "Schlecht"
        }
    }
}

public enum GassiWalkError: LocalizedError {
    case completed, invalidTime, invalidScore, invalidExtra, missing, newerFormat

    public var errorDescription: String? {
        switch self {
        case .invalidExtra: "Zusatzfelder müssen ein gültiges JSON-Objekt sein."
        case .missing: "Diese Runde ist nicht vorhanden oder wurde gelöscht."
        case .newerFormat: "Ein Eintrag stammt aus einer neueren Atlas-Version und wird nicht überschrieben."
        case .completed: "Diese Runde ist bereits beendet."
        case .invalidTime: "Die Zeitangaben passen nicht zusammen. Bitte Start, Ende und Pausen prüfen."
        case .invalidScore: "Bewertungen müssen zwischen 1 und 7 liegen oder offen bleiben."
        }
    }
}

public struct GassiPause: Codable, Equatable, Sendable {
    public let startedAt: Date
    public fileprivate(set) var endedAt: Date?
    public init(startedAt: Date, endedAt: Date? = nil) {
        self.startedAt = startedAt; self.endedAt = endedAt
    }
}

public struct GassiWalk: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public private(set) var startedAt: Date
    public private(set) var endedAt: Date?
    public let timeZoneID: String
    public internal(set) var entryKind: GassiEntryKind?
    public internal(set) var routeSource: GassiRouteSource?
    public var isManualEntry: Bool { entryKind == .manual }
    public var hasDrawnRoute: Bool { routeSource == .drawn }
    public var hasCorrectedRoute: Bool { routeSource == .corrected }
    public var routeRequested: Bool
    public var foodBefore: Bool?
    public var withIzzy: Bool?
    public var extra: GassiExtra = "{}"
    public var lameness: Double?
    public var motivation: Double?
    public var elevator: GassiCheckpoint? = .ok
    public var hallway: GassiCheckpoint? = .ok
    public var courtyard: GassiCheckpoint? = .ok
    public var notes = ""
    public private(set) var pauses: [GassiPause] = []

    /// Pause in der Anzeige: harte Pause (ältere Runden) oder markierte Pause (`isResting`, #67).
    public var isPaused: Bool { isHardPaused || isResting }
    /// Frühere harte Pause: Zeit und GPS stehen. Neue Runden pausieren nur noch markiert (`startRest`).
    public var isHardPaused: Bool { endedAt == nil && pauses.last?.endedAt == nil && !pauses.isEmpty }

    /// Harte und markierte Pausen als Zeiträume, vereinigt; eine offene endet bei `end`.
    private func pauseIntervals(until end: Date?) -> [(start: Date, end: Date?)] {
        let all = (pauses.map { ($0.startedAt, $0.endedAt) } + restMarks.map { ($0.startedAt, $0.endedAt) })
            .sorted { $0.0 < $1.0 }
        var merged: [(start: Date, end: Date?)] = []
        for (start, stop) in all {
            if let last = merged.last, last.end.map({ start <= $0 }) ?? true {
                if let lastEnd = last.end, let stop {
                    merged[merged.count - 1].end = max(lastEnd, stop)
                } else {
                    merged[merged.count - 1].end = nil
                }
            } else {
                merged.append((start, stop))
            }
        }
        return merged.map { ($0.start, $0.end ?? end) }
    }

    /// Startzeit für einen Systemtimer der aktiven Dauer: abgeschlossene Pausen verschieben den Start.
    public var activeClockStart: Date {
        startedAt.addingTimeInterval(pauseIntervals(until: nil).reduce(0) { total, pause in
            guard let end = pause.end else { return total }
            return total + end.timeIntervalSince(pause.start)
        })
    }

    /// Während einer offenen Pause friert der aktive Systemtimer an diesem Zeitpunkt ein.
    public var openPauseStart: Date? {
        guard isPaused else { return nil }
        return pauseIntervals(until: nil).last { $0.end == nil }?.start
    }

    /// Ob die Runde Pausen hat (hart oder markiert).
    public var hasPauses: Bool { !pauses.isEmpty || !restMarks.isEmpty }

    public func requiresEditConfirmation(at now: Date) -> Bool {
        guard let endedAt else { return false }
        return now.timeIntervalSince(endedAt) >= 5 * 60
    }

    public init(id: UUID = UUID(), startedAt: Date, endedAt: Date? = nil,
                timeZoneID: String = TimeZone.current.identifier, recordRoute: Bool = false,
                pauses: [GassiPause] = []) {
        self.id = id; self.startedAt = startedAt; self.endedAt = endedAt
        self.timeZoneID = timeZoneID; self.routeRequested = recordRoute; self.pauses = pauses
    }

    public var isRunning: Bool { endedAt == nil }
    public func activeDuration(at now: Date) -> TimeInterval { totalDuration(at: now) - pauseDuration(at: now) }

    public func day(in calendar: Calendar) -> String {
        var calendar = calendar
        calendar.timeZone = TimeZone(identifier: timeZoneID) ?? calendar.timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: startedAt)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    public func totalDuration(at now: Date) -> TimeInterval {
        max(0, (endedAt ?? now).timeIntervalSince(startedAt))
    }

    /// Harte und markierte Pausen zusammen; die Gehzeit (`activeDuration`) rechnet sie heraus.
    public func pauseDuration(at now: Date) -> TimeInterval {
        let end = endedAt ?? now
        return pauseIntervals(until: end).reduce(0) { total, pause in
            total + max(0, min(pause.end ?? end, end).timeIntervalSince(min(pause.start, end)))
        }
    }

    public mutating func pause(at date: Date) throws {
        guard endedAt == nil else { throw GassiWalkError.completed }
        if isPaused { return }
        guard date >= (pauses.last?.endedAt ?? startedAt) else { throw GassiWalkError.invalidTime }
        pauses.append(GassiPause(startedAt: date))
    }

    public mutating func resume(at date: Date) throws {
        guard endedAt == nil else { throw GassiWalkError.completed }
        guard isPaused else { return }
        guard date >= pauses[pauses.count - 1].startedAt else { throw GassiWalkError.invalidTime }
        pauses[pauses.count - 1].endedAt = date
    }

    public mutating func finish(at date: Date) throws {
        if endedAt != nil { return }
        let lastEvent = pauses.last.map { $0.endedAt ?? $0.startedAt } ?? startedAt
        let lastRest = restMarks.last.map { $0.endedAt ?? $0.startedAt } ?? startedAt
        guard date >= max(lastEvent, lastRest) else { throw GassiWalkError.invalidTime }
        if isResting { try endRest(at: date) }
        if isHardPaused { pauses[pauses.count - 1].endedAt = date }
        endedAt = date
    }

    public func validate() throws {
        // Nachgetragene Runden sind immer abgeschlossen.
        guard entryKind != .manual || endedAt != nil else { throw GassiWalkError.invalidTime }
        guard let data = extra.data(using: .utf8),
              (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else {
            throw GassiWalkError.invalidExtra
        }
        guard TimeZone(identifier: timeZoneID) != nil else { throw GassiWalkError.invalidTime }
        guard startedAt.timeIntervalSince1970.isFinite,
              endedAt?.timeIntervalSince1970.isFinite != false,
              endedAt.map({ $0 >= startedAt }) ?? true else { throw GassiWalkError.invalidTime }
        for score in [lameness, motivation].compactMap({ $0 }) {
            guard score.isFinite, (1...7).contains(score) else { throw GassiWalkError.invalidScore }
        }
        var previous = startedAt
        for (index, pause) in pauses.enumerated() {
            guard pause.startedAt.timeIntervalSince1970.isFinite,
                  pause.startedAt >= previous else { throw GassiWalkError.invalidTime }
            if let end = pause.endedAt {
                guard end.timeIntervalSince1970.isFinite, end >= pause.startedAt,
                      endedAt.map({ end <= $0 }) ?? true else { throw GassiWalkError.invalidTime }
                previous = end
            } else {
                guard endedAt == nil, index == pauses.count - 1 else { throw GassiWalkError.invalidTime }
            }
        }
    }

    /// Nur lokal neu gesetzte Zeiten normalisieren; gelesene historische Werte bleiben unverändert.
    mutating func normalizeLocalTimes(comparedTo original: GassiWalk? = nil) throws {
        try validate()
        if startedAt != original?.startedAt { startedAt = gassiMicrosecondFloor(startedAt) }
        var previous = startedAt
        pauses = pauses.enumerated().map { index, pause in
            let old = original.flatMap { index < $0.pauses.count ? $0.pauses[index] : nil }
            let start = pause.startedAt == old?.startedAt ? pause.startedAt
                : gassiMicrosecondTime(pause.startedAt, notBefore: previous)
            let end = pause.endedAt == old?.endedAt ? pause.endedAt
                : pause.endedAt.map { gassiMicrosecondTime($0, notBefore: start) }
            previous = end ?? start
            return GassiPause(startedAt: start, endedAt: end)
        }
        if endedAt != original?.endedAt {
            endedAt = endedAt.map { gassiMicrosecondTime($0, notBefore: previous) }
        }
        try validate()
    }

    /// Korrigiert Zeiten atomar, ohne eine Runde zu öffnen oder abzuschließen.
    public mutating func correctTimes(start: Date, end: Date?) throws {
        var candidate = self
        guard (end == nil) == (endedAt == nil) else { throw GassiWalkError.invalidTime }
        candidate.startedAt = start
        candidate.endedAt = end
        try candidate.validate()
        try candidate.clipRestMarks()
        self = candidate
    }
}

/// Unveränderter JSON-Objekt-Text übernommener Zusatzfelder.
public typealias GassiExtra = String

/// Monotone Quantisierung: Start wird nicht aufgerundet, gleichzeitige Ereignisse bleiben geordnet.
func gassiMicrosecondFloor(_ date: Date) -> Date {
    var micros = (date.timeIntervalSince1970 * 1_000_000).rounded(.down)
    var result = Date(timeIntervalSince1970: micros / 1_000_000)
    // Die Double-Multiplikation kann unmittelbar unter einer Mikrosekunde aufrunden.
    if result > date {
        micros -= 1
        result = Date(timeIntervalSince1970: micros / 1_000_000)
    }
    return result
}

/// Eine historische Pause kann noch Submikrosekunden enthalten. Neue Folgezeiten dürfen sie nicht überholen.
private func gassiMicrosecondTime(_ date: Date, notBefore lowerBound: Date) -> Date {
    let result = gassiMicrosecondFloor(date)
    guard result < lowerBound else { return result }
    let floor = gassiMicrosecondFloor(lowerBound)
    if floor == lowerBound { return lowerBound }
    return Date(timeIntervalSince1970: ((floor.timeIntervalSince1970 * 1_000_000).rounded() + 1) / 1_000_000)
}
