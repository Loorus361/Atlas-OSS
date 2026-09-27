import SwiftUI

/// Fütterung vor der Runde (Issue #15): abgeleitet aus den erfassten Fütterungen statt manuell erfasst.
/// Ein früher gespeicherter Wert „Futter vor Gassi“ bleibt als erfasste Angabe lesbar stehen.
struct WalkFeedingRows: View {
    @Environment(RosieModel.self) private var rosie
    let walk: GassiWalk

    var body: some View {
        let status = GassiFeedingStatus.derive(start: walk.startedAt, feedings: rosie.feedingTimes)
        LabeledContent("Letzte Fütterung", value: GassiText.feeding(status, calendar: DayKey.calendar))
        if let recorded = walk.foodBefore {
            LabeledContent("Futter vor Gassi (erfasst)", value: GassiText.yesNo(recorded))
        }
    }
}
