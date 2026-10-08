import Foundation
#if canImport(AtlasRhythmLogic)
import AtlasRhythmLogic
#endif

// Rhythmus für Einnahmen und eigenes Wiegen (Entwurf D, Entscheidung 11, Bauregel 1). Vorläufig nur auf diesem Gerät
// gespeichert und nicht abgeglichen: Die Servertabellen haben dafür keine Spalte (docs/PRIVAT.md#rhythmus).

/// Was einen Rhythmus bekommen kann.
enum PrivateRoutineSubject: Hashable, Sendable {
    case tracker(UUID)
    case weight

    /// Schlüssel der lokalen Tabelle `private_routine`.
    var key: String {
        switch self {
        case .tracker(let id): "tracker.\(id.uuidString.lowercased())"
        case .weight: "weight"
        }
    }

    init?(key: String) {
        if key == "weight" { self = .weight; return }
        guard key.hasPrefix("tracker."), let id = UUID(uuidString: String(key.dropFirst("tracker.".count))) else { return nil }
        self = .tracker(id)
    }
}

/// Rhythmus samt Starttag (Tag der ersten Einrichtung). Ohne Eintrag gilt er ab dem Starttag als fällig.
struct PrivateRoutine: Equatable, Sendable {
    var rhythm: Rhythm
    var startDay: String
}

/// Fälligkeit gegenüber heute. `days` < 0 überfällig, 0 heute, > 0 später.
struct PrivateRoutineDue: Equatable, Sendable {
    var dueDay: String
    var days: Int
    var isDue: Bool { days <= 0 }
    var text: String { RhythmText.due(inDays: days) }
}

enum PrivateRoutineDerivation {
    /// Letzter Tag mit einem Eintrag: Einnahme des Trackers bzw. eigenes Gewicht. Jeder Eintrag zählt, auch einer
    /// ohne Menge oder vor Einrichtung des Rhythmus; ein Eintrag deckt alle zurückliegenden Termine ab.
    static func lastDay(_ subject: PrivateRoutineSubject, intakes: [PrivateIntake], weights: [PrivateWeight]) -> String? {
        switch subject {
        case .tracker(let id): intakes.filter { $0.trackerID == id }.map(\.day).max()
        case .weight: weights.map(\.day).max()
        }
    }

    static func due(_ routine: PrivateRoutine, lastDay: String?, today: String) throws -> PrivateRoutineDue {
        let due = try routine.rhythm.dueDay(startDay: routine.startDay, lastDone: lastDay)
        return PrivateRoutineDue(dueDay: due, days: try RhythmDay.distance(from: today, to: due))
    }
}

/// Gespeicherte Form (Format 1): ausdrückliche Felder statt der Swift-Codierung des Enums, damit eine spätere
/// Umbenennung im Code gespeicherte Rhythmen nicht unlesbar macht.
struct PrivateRoutinePayload: Codable, Equatable {
    var kind: String
    var count: Int?
    var unit: String?
    var weekdays: [Int]
    var start_day: String

    init(_ routine: PrivateRoutine) {
        switch routine.rhythm {
        case .interval(let count, let unit):
            kind = "interval"; self.count = count; self.unit = unit.rawValue; weekdays = []
        case .weekdays(let days):
            kind = "weekdays"; count = nil; unit = nil; weekdays = days.map(\.rawValue).sorted()
        }
        start_day = routine.startDay
    }

    func routine() throws -> PrivateRoutine {
        let rhythm: Rhythm
        switch kind {
        case "interval":
            guard let count, let unit = unit.flatMap(RhythmUnit.init(rawValue:)), weekdays.isEmpty else {
                throw PrivateError.invalid("Ungültiger Rhythmus.")
            }
            rhythm = .interval(count: count, unit: unit)
        case "weekdays":
            let days = weekdays.compactMap(RhythmWeekday.init(rawValue:))
            guard count == nil, unit == nil, days.count == weekdays.count, weekdays == Set(weekdays).sorted() else {
                throw PrivateError.invalid("Ungültiger Rhythmus.")
            }
            rhythm = .weekdays(Set(days))
        default: throw PrivateError.invalid("Unbekannter Rhythmus.")
        }
        if let message = rhythm.validationMessage { throw PrivateError.invalid(message) }
        _ = try PrivateDay.date(start_day)
        return PrivateRoutine(rhythm: rhythm, startDay: start_day)
    }
}
