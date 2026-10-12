import Foundation
#if canImport(AtlasRhythmLogic)
import AtlasRhythmLogic
#endif

/// Gemeinsame deutsche Anzeige für Mac und iPhone.
enum CareText {
    static func schedule(_ schedule: CareSchedule) -> String { RhythmText.rule(schedule) }
    static func status(_ status: CareTaskStatus) -> String {
        switch status {
        case .overdue(let days): RhythmText.due(inDays: -days)
        case .today: RhythmText.due(inDays: 0)
        case .soon(let days), .later(let days): RhythmText.due(inDays: days)
        case .paused: "pausiert"
        }
    }
}
