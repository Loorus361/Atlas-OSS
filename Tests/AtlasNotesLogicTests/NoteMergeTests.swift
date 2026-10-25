import Foundation
import Testing
@testable import AtlasNotesLogic

/// Folgenreiche Fälle aus docs/SYNC.md: kein stilles Überschreiben, keine Wiederbelebung, keine Duplikate.
struct NoteMergeTests {
    let id = UUID()
    let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    func server(_ body: String, v: Int, deleted: Bool = false, by: String = "chatgpt") -> ServerNote {
        ServerNote(id: id, body: body, url: nil, version: v, createdAt: t0, updatedAt: t0.addingTimeInterval(Double(v)),
                   deletedAt: deleted ? t0 : nil, changeSeq: Int64(v), updatedBy: by)
    }

    func local(_ body: String, base: Int, pending: Bool, deleted: Bool = false) -> LocalNote {
        LocalNote(id: id, body: body, createdAt: t0, updatedAt: t0, deletedAt: deleted ? t0 : nil,
                  serverVersion: base, pending: pending)
    }

    @Test func newServerNoteIsAdopted() {
        let merged = NoteMerge.apply(server("Hallo", v: 1), to: nil)
        #expect(merged.body == "Hallo" && merged.serverVersion == 1 && !merged.pending)
    }

    @Test func olderServerRowFromOverlapDoesNotRollBack() {
        let merged = NoteMerge.apply(server("alt", v: 2), to: local("neu", base: 3, pending: false))
        #expect(merged.body == "neu" && merged.serverVersion == 3)
    }

    @Test func offlineEditMeetsChatGPTEditKeepsBothVersions() {
        let merged = NoteMerge.apply(server("von ChatGPT", v: 3), to: local("offline getippt", base: 2, pending: true))
        #expect(merged.body == "offline getippt")
        #expect(merged.pending)
        #expect(merged.conflict?.body == "von ChatGPT")
    }

    @Test func identicalContentIsNotAConflict() {
        let merged = NoteMerge.apply(server("gleich", v: 3), to: local("gleich", base: 2, pending: true))
        #expect(merged.conflict == nil && !merged.pending && merged.serverVersion == 3)
    }

    @Test func deletionFromServerIsNotRevivedByStaleDevice() {
        let merged = NoteMerge.apply(server("x", v: 4, deleted: true), to: local("x", base: 3, pending: false))
        #expect(merged.isDeleted)
    }

    @Test func offlineEditAgainstServerDeletionIsAConflict() {
        let merged = NoteMerge.apply(server("x", v: 4, deleted: true), to: local("weiter bearbeitet", base: 3, pending: true))
        #expect(!merged.isDeleted && merged.conflict?.deletedAt != nil)
    }

    @Test func pushOkWhileTypingKeepsNewTextPending() {
        let sent = NoteMerge.Sent(content: NoteContent(body: "a", url: nil, deleted: false), baseVersion: 1)
        let current = local("ab", base: 1, pending: true)
        let after = NoteMerge.afterPush(current, sent: sent, result: .ok(server("a", v: 2, by: "iphone")))
        #expect(after.body == "ab" && after.pending && after.serverVersion == 2)
    }

    @Test func retriedPushThatAlreadyLandedIsNoConflict() {
        let sent = NoteMerge.Sent(content: NoteContent(body: "a", url: nil, deleted: false), baseVersion: 1)
        let after = NoteMerge.afterPush(local("a", base: 1, pending: true), sent: sent,
                                        result: .conflict(server("a", v: 2, by: "iphone")))
        #expect(after.conflict == nil && !after.pending && after.serverVersion == 2)
    }

    @Test func areaChangeElsewhereIsAConflictWithOfflineAreaChange() {
        var mine = local("x", base: 1, pending: true)
        mine.area = "rosie"
        var theirs = server("x", v: 2)
        theirs.area = "privat"
        #expect(NoteMerge.apply(theirs, to: mine).conflict?.area == "privat")
        theirs.area = "rosie"
        #expect(NoteMerge.apply(theirs, to: mine).conflict == nil)
    }

    // Review Astra, Befund 1: offline angelegt und gelöscht darf den Abgleich nicht blockieren.
    @Test func offlineCreatedThenDeletedIsNotUploaded() {
        let deletedDraft = local("x", base: 0, pending: true, deleted: true)
        #expect(!NoteMerge.isUploadable(deletedDraft))
        #expect(!NoteMerge.isUploadable(local("  \n", base: 0, pending: true)))
        #expect(NoteMerge.isUploadable(local("x", base: 0, pending: true)))
        #expect(NoteMerge.isUploadable(local("x", base: 2, pending: true, deleted: true)))
    }

    @Test func lostCreateResponseThenDeletedRebasesDeletionOnOwnCreate() {
        let merged = NoteMerge.apply(server("x", v: 1, by: "iphone"), to: local("x", base: 0, pending: true, deleted: true))
        #expect(merged.isDeleted && merged.pending && merged.serverVersion == 1 && merged.conflict == nil)
        #expect(NoteMerge.isUploadable(merged))
    }

    @Test func lostCreateResponseButEditedElsewhereIsAConflict() {
        let merged = NoteMerge.apply(server("von ChatGPT", v: 2), to: local("x", base: 0, pending: true, deleted: true))
        #expect(merged.conflict?.body == "von ChatGPT")
    }

    // Review Astra, Befund 4: Server kennt die Notiz nicht (mehr) → lokal behalten und neu anlegen.
    @Test func missingOnServerKeepsLocalAndReuploads() {
        let sent = NoteMerge.Sent(content: NoteContent(body: "a", url: nil, deleted: false), baseVersion: 3)
        let after = NoteMerge.afterPush(local("a", base: 3, pending: true), sent: sent, result: .missing)
        #expect(after.body == "a" && after.pending && after.serverVersion == 0 && NoteMerge.isUploadable(after))
    }

    @Test func resolutionsKeepData() {
        var conflicted = local("meins", base: 2, pending: true)
        conflicted.conflict = server("deins", v: 3)

        let mine = NoteMerge.resolve(conflicted, .keepMine, now: t0)
        #expect(mine.count == 1 && mine[0].body == "meins" && mine[0].serverVersion == 3 && mine[0].pending && mine[0].conflict == nil)

        let theirs = NoteMerge.resolve(conflicted, .takeTheirs, now: t0)
        #expect(theirs[0].body == "deins" && !theirs[0].pending)

        let copyID = UUID()
        let both = NoteMerge.resolve(conflicted, .keepBoth(newID: copyID), now: t0)
        #expect(both.count == 2 && both[0].body == "deins" && both[1].id == copyID && both[1].body == "meins" && both[1].serverVersion == 0)

        let merged = NoteMerge.resolve(conflicted, .merged("beides"), now: t0)
        #expect(merged[0].body == "beides" && merged[0].serverVersion == 3 && merged[0].pending)
    }
}

struct SyncHealthTests {
    let now = Date(timeIntervalSince1970: 1_790_000_000)

    @Test func greenOnlyWithFreshConfirmation() {
        let fresh = SyncSnapshot(connection: .reachable, lastSuccess: now.addingTimeInterval(-30), pending: 0, conflicts: 0)
        #expect(SyncHealth.evaluate(fresh, now: now) == .good)
        let stale = SyncSnapshot(connection: .reachable, lastSuccess: now.addingTimeInterval(-600), pending: 0, conflicts: 0)
        #expect(SyncHealth.evaluate(stale, now: now) == .attention)
        let never = SyncSnapshot(connection: .reachable, lastSuccess: nil, pending: 0, conflicts: 0)
        #expect(SyncHealth.evaluate(never, now: now) == .attention)
    }

    @Test func pendingConflictOfflineAndFailures() {
        let base = SyncSnapshot(connection: .reachable, lastSuccess: now, pending: 0, conflicts: 0)
        var s = base; s.pending = 1
        #expect(SyncHealth.evaluate(s, now: now) == .attention)
        s = base; s.conflicts = 1
        #expect(SyncHealth.evaluate(s, now: now) == .attention)
        s = base; s.connection = .offline
        #expect(SyncHealth.evaluate(s, now: now) == .attention)
        s = base; s.connection = .failing(since: now.addingTimeInterval(-60))
        #expect(SyncHealth.evaluate(s, now: now) == .attention)
        s = base; s.connection = .failing(since: now.addingTimeInterval(-3600))
        #expect(SyncHealth.evaluate(s, now: now) == .problem)
        s = base; s.connection = .signedOut
        #expect(SyncHealth.evaluate(s, now: now) == .problem)        // App-Start vor dem ersten Abgleich: gelb „Wird geprüft“, nie rot (#107).
        let starting = SyncSnapshot(connection: .starting, lastSuccess: nil, pending: 0, conflicts: 0)
        #expect(SyncHealth.evaluate(starting, now: now) == .attention && SyncHealth.label(starting, now: now) == "Wird geprüft")
    }

    @Test func linkDetectionAndTitle() {
        #expect(NoteText.link(in: " https://example.com/a \n") == "https://example.com/a")
        #expect(NoteText.link(in: "siehe https://example.com") == nil)
        #expect(NoteText.link(in: "Xyz.com") == "https://Xyz.com")
        #expect(NoteText.link(in: "apple.com/de/") == "https://apple.com/de/")
        #expect(NoteText.link(in: "Version 1.5") == nil)
        #expect(NoteText.link(in: "z.B.") == nil)
        #expect(NoteText.link(in: "mailto:a@b.de") == nil)
        #expect(NoteText.title("\n\n# Einkauf\nMilch") == "Einkauf")
        #expect(NoteText.preview("Einkauf\n\nMilch") == "Milch")
    }
}

struct NoteTrashTests {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Berlin")!; return c }()
    let now = Date(timeIntervalSince1970: 1_790_000_000)

    func deleted(daysAgo: Int, body: String = "Text") -> LocalNote {
        let at = cal.date(byAdding: .day, value: -daysAgo, to: now)!
        return LocalNote(body: body, createdAt: at, updatedAt: at, deletedAt: at, serverVersion: 2, pending: false)
    }

    @Test func keepsDeletedNotesForThirtyDays() {
        #expect(NoteTrash.contains(deleted(daysAgo: 0), now: now, calendar: cal))
        #expect(NoteTrash.daysLeft(deletedAt: deleted(daysAgo: 0).deletedAt!, now: now, calendar: cal) == 30)
        #expect(NoteTrash.contains(deleted(daysAgo: 29), now: now, calendar: cal))
        #expect(!NoteTrash.contains(deleted(daysAgo: 30), now: now, calendar: cal))
    }

    @Test func emptiedTombstonesAndActiveNotesAreNotInTrash() {
        #expect(!NoteTrash.contains(deleted(daysAgo: 1, body: ""), now: now, calendar: cal))
        let active = LocalNote(body: "x", createdAt: now, updatedAt: now)
        #expect(!NoteTrash.contains(active, now: now, calendar: cal))
    }
}
