import Foundation
#if canImport(AtlasRhythmLogic)
import AtlasRhythmLogic
#endif

// Pflegeregeln sind der gemeinsame Rhythmus (AtlasRhythm/). Gespeichert und abgeglichen wird weiter über die eigenen
// Spalten (`CareScheduleFields`); Namen und Codierung bleiben gleich, bestehende Aufgaben werden nicht umgedeutet.

/// ISO-Wochentage: Montag = 1, Sonntag = 7.
typealias CareWeekday = RhythmWeekday
typealias CareIntervalUnit = RhythmUnit
typealias CareSchedule = Rhythm

extension Rhythm {
    func validate() throws {
        if let message = validationMessage { throw CareError.invalid(message) }
    }
}
