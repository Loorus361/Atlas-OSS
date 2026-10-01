import Foundation
import GRDB

extension RosieStore {
    static let feedingDraftKey = "feeding_draft_v1"

    func feedingDraft() throws -> FeedingDraft? {
        try writer.read { db in
            try Self.meta(Self.feedingDraftKey, in: db).map { try JSONDecoder().decode(FeedingDraft.self, from: $0) }
        }
    }

    /// Kein ausstehender Upload und keine Änderung an gegebenen Fütterungen.
    func saveFeedingDraft(_ draft: FeedingDraft?) throws {
        let data = try draft.map { try JSONEncoder().encode($0) }
        try writer.write { try Self.setMeta(Self.feedingDraftKey, data, in: $0) }
    }
}
