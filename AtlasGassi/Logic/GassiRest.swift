import Foundation

/// Markierte Pause einer Runde („Pause gemacht“, Issue #67): Anders als die frühere harte Pause (`GassiPause`)
/// laufen Zeit und GPS weiter. Die Gehzeit rechnet markierte Pausen heraus; erkannte Aufenthalte, die eine
/// Markierung überlappen, gelten als Pause statt als unfreiwilliger Stopp.
public struct GassiRestMark: Codable, Equatable, Sendable {
    public let startedAt: Date
    public internal(set) var endedAt: Date?
    public init(startedAt: Date, endedAt: Date? = nil) {
        self.startedAt = startedAt; self.endedAt = endedAt
    }
}

/// Liegt ohne eigene Serverspalte im JSON-Objekt `extra` unter `rest_marks` als
/// `[{"started_at": s, "ended_at": s | null}]` (s = Sekunden seit 1970), geordnet und überschneidungsfrei; eine offene
/// Markierung nur als letzte einer laufenden Runde. Ältere App-Stände geben den Schlüssel unverändert weiter.
enum GassiRestWire {
    static let key = "rest_marks"
    private struct Mark: Codable {
        var started_at: Double
        var ended_at: Double?
        enum CodingKeys: String, CodingKey { case started_at, ended_at }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(started_at, forKey: .started_at)
            try c.encode(ended_at, forKey: .ended_at)
        }
    }

    /// `nil`: Schlüssel fehlt oder ist `null`. Wirft `newerFormat`, wenn der Wert nicht diesem Format entspricht.
    static func decode(_ value: GassiJSONValue?) throws -> [GassiRestMark]? {
        guard let value, value != .null else { return nil }
        guard case .array = value,
              let marks = try? gassiDecode([Mark].self, gassiJSON(value)) else { throw GassiWalkError.newerFormat }
        return marks.map {
            GassiRestMark(startedAt: Date(timeIntervalSince1970: $0.started_at),
                          endedAt: $0.ended_at.map(Date.init(timeIntervalSince1970:)))
        }
    }

    static func encode(_ marks: [GassiRestMark]) throws -> GassiJSONValue {
        let json = try gassiJSON(marks.map { Mark(started_at: $0.startedAt.timeIntervalSince1970,
                                                  ended_at: $0.endedAt?.timeIntervalSince1970) })
        return try gassiDecode(GassiJSONValue.self, json)
    }
}

extension GassiWalk {
    /// Markierte Pausen; ein unlesbarer Wert (neuere Version) zählt für die Anzeige als keine Markierung.
    public var restMarks: [GassiRestMark] { (try? storedRestMarks()) ?? [] }

    func storedRestMarks() throws -> [GassiRestMark] {
        let object: [String: GassiJSONValue]
        do { object = try gassiDecode([String: GassiJSONValue].self, extra) } catch { throw GassiWalkError.invalidExtra }
        return try GassiRestWire.decode(object[GassiRestWire.key]) ?? []
    }

    /// Ersetzt nur den Schlüssel `rest_marks` (leer = entfernt); alle übrigen Schlüssel in `extra` bleiben erhalten.
    mutating func setRestMarks(_ marks: [GassiRestMark]) throws {
        var object: [String: GassiJSONValue]
        do { object = try gassiDecode([String: GassiJSONValue].self, extra) } catch { throw GassiWalkError.invalidExtra }
        _ = try GassiRestWire.decode(object[GassiRestWire.key])
        try Self.validateRest(marks, startedAt: startedAt, endedAt: endedAt)
        if marks.isEmpty { object.removeValue(forKey: GassiRestWire.key) } else { object[GassiRestWire.key] = try GassiRestWire.encode(marks) }
        extra = try gassiJSON(object)
    }

    /// Läuft gerade eine markierte Pause?
    public var isResting: Bool { endedAt == nil && restMarks.last.map { $0.endedAt == nil } == true }

    /// Knopf „Pause“ einer laufenden Runde: markiert ab jetzt, Zeit und GPS laufen weiter.
    public mutating func startRest(at date: Date) throws {
        guard endedAt == nil else { throw GassiWalkError.completed }
        var marks = try storedRestMarks()
        if marks.last?.endedAt == nil, !marks.isEmpty { return }
        let date = gassiMicrosecondFloor(date)
        guard date >= (marks.last?.endedAt ?? startedAt) else { throw GassiWalkError.invalidTime }
        marks.append(GassiRestMark(startedAt: date))
        try setRestMarks(marks)
    }

    /// Knopf „Weiter“: beendet die offene Markierung.
    public mutating func endRest(at date: Date) throws {
        guard endedAt == nil else { throw GassiWalkError.completed }
        var marks = try storedRestMarks()
        guard let last = marks.last, last.endedAt == nil else { return }
        let date = max(gassiMicrosecondFloor(date), last.startedAt)
        marks[marks.count - 1].endedAt = date
        try setRestMarks(marks)
    }

    /// Nachträglich markieren oder Markierung entfernen, z. B. für einen erkannten Aufenthalt, wenn der Knopf vergessen
    /// wurde. Markieren vereinigt mit überlappenden Markierungen; Entfernen löscht alle, die den Zeitraum überlappen.
    /// Eine offene Markierung einer laufenden Runde bleibt dabei unberührt.
    public mutating func setRest(from start: Date, to end: Date, rested: Bool) throws {
        guard start <= end else { throw GassiWalkError.invalidTime }
        let marks = try storedRestMarks()
        let open = marks.last.flatMap { $0.endedAt == nil ? $0 : nil }
        let closed = open == nil ? marks : Array(marks.dropLast())
        func overlaps(_ mark: GassiRestMark) -> Bool { mark.startedAt <= end && (mark.endedAt ?? end) >= start }
        var result = closed.filter { !overlaps($0) }
        if rested {
            let touching = closed.filter(overlaps)
            let lower = min(start, touching.map(\.startedAt).min() ?? start)
            let upper = max(end, touching.compactMap(\.endedAt).max() ?? end)
            if let open, upper >= open.startedAt { throw GassiWalkError.invalidTime }
            result.append(GassiRestMark(startedAt: lower, endedAt: upper))
            result.sort { $0.startedAt < $1.startedAt }
        }
        if let open { result.append(open) }
        try setRestMarks(result)
    }

    /// Hält Markierungen innerhalb der Runde, z. B. nach einer Zeitkorrektur; ganz außerhalb liegende entfallen.
    mutating func clipRestMarks() throws {
        // Unlesbare Markierungen (neuere Version) bleiben unverändert stehen.
        guard let marks = try? storedRestMarks(), !marks.isEmpty else { return }
        let clipped: [GassiRestMark] = marks.compactMap { mark in
            let start = max(mark.startedAt, startedAt)
            // Offene Markierung einer inzwischen beendeten Runde endet mit der Runde.
            let end = (mark.endedAt ?? endedAt).map { value in endedAt.map { min(value, $0) } ?? value }
            if let endedAt, start > endedAt { return nil }
            if let end, end < start { return nil }
            return GassiRestMark(startedAt: start, endedAt: end)
        }
        try setRestMarks(clipped)
    }

    static func validateRest(_ marks: [GassiRestMark], startedAt: Date, endedAt: Date?) throws {
        var previous = startedAt
        for (index, mark) in marks.enumerated() {
            guard mark.startedAt.timeIntervalSince1970.isFinite, mark.startedAt >= previous,
                  endedAt.map({ mark.startedAt <= $0 }) ?? true else { throw GassiWalkError.invalidTime }
            if let end = mark.endedAt {
                guard end.timeIntervalSince1970.isFinite, end >= mark.startedAt,
                      endedAt.map({ end <= $0 }) ?? true else { throw GassiWalkError.invalidTime }
                previous = end
            } else {
                guard endedAt == nil, index == marks.count - 1 else { throw GassiWalkError.invalidTime }
                previous = mark.startedAt
            }
        }
    }

    /// Aufenthalte mit Kennzeichnung, ob sie eine markierte Pause überlappen.
    public func applyingRest(to dwells: [GassiDwell]) -> [GassiDwell] {
        let marks = restMarks
        guard !marks.isEmpty else { return dwells }
        return dwells.map { dwell in
            var dwell = dwell
            dwell.rested = marks.contains { mark in
                mark.startedAt < dwell.endedAt && (mark.endedAt ?? endedAt ?? .distantFuture) > dwell.startedAt
            }
            return dwell
        }
    }
}
