import Testing
@testable import AtlasCloudLogic

@MainActor
struct SyncNoticesTests {
    @Test func groupsRejectionsAndKeepsLaterOnesUntilAcknowledgement() throws {
        let notices = SyncNotices()
        notices.add("Pflege & Gewicht", "Aufgabe")
        notices.add("Pflege & Gewicht", "Zielgewicht")
        notices.presentIfNeeded()
        let first = try #require(notices.presented)
        #expect(first.text.contains("Aufgabe") && first.text.contains("Zielgewicht"))

        notices.add("Rosie", "Plan")
        notices.add("Privat", "Tracker")
        notices.presentIfNeeded()
        #expect(notices.presented == first)
        notices.presented = nil
        notices.presentIfNeeded()
        let next = try #require(notices.presented)
        #expect(next.text.contains("Rosie") && next.text.contains("Tracker"))
        notices.presented = nil
        #expect(!notices.canPresent)
    }
}
