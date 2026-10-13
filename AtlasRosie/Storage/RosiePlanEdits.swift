import Foundation
import GRDB

extension RosieStore {
    /// Planpflege auf dem iPhone: keine historischen Pläne ändern; abgeschlossene Portionen bleiben Snapshots.
    /// Der beim Öffnen gelesene Planbestand verhindert, dass ein inzwischen abgeglichener Plan überschrieben wird.
    func savePlan(_ plan: FeedingPlan, expectedPlans: [FeedingPlan], now: Date = .now) throws {
        try plan.validate()
        guard plan.effectiveDate >= DayKey.string(now) else {
            throw FeedingFailure.invalid("Neue Pläne können ab heute gelten. Historische Tage behalten ihren Plan.")
        }
        try writer.write { db in
            let content = try Self.content(db)
            guard !content.hasUnreadableRecords else { throw FeedingFailure.invalid("Bitte zuerst Atlas aktualisieren: Einträge in neuerem Format vorhanden.") }
            func normalized(_ plans: [FeedingPlan]) throws -> [StoredPlanRow] {
                try plans.map(StoredPlanRow.init).sorted { $0.id < $1.id }
            }
            guard try normalized(content.plans) == normalized(expectedPlans) else {
                throw FeedingFailure.invalid("Der Futterplan wurde inzwischen geändert. Bitte neu öffnen.")
            }
            var saved = plan
            if let existing = FeedingDayDerivation.effectivePlans(content.plans).first(where: { $0.effectiveDate == plan.effectiveDate }) {
                saved.id = existing.id
            }
            try Self.upsert(try StoredPlanRow(saved), now: now, in: db)
        }
    }
}
