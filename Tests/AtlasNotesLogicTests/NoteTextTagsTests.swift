import Foundation
import Testing
@testable import AtlasNotesLogic

/// `#Tag` im Notiztext: Erkennung und Übernahme ins Tag-Feld, ohne bestehende Notizen umzudeuten.
struct NoteTextTagsTests {
    @Test func recognizesTagsAtWordStartWithUmlautsAndDigits() {
        let text = "#Tierarzt fragen (#Pfote) und #größe2 #tier-arzt, #über_uns. „#zitat“"
        #expect(NoteTextTags.tags(in: text) == ["Tierarzt", "Pfote", "größe2", "tier-arzt", "über_uns", "zitat"])
    }

    @Test func ignoresHeadingsNumbersUrlsAndMidWordHashes() {
        let text = """
        # Titel
        ## Unterpunkt
        Termin #1 am #2026 und #12-3
        https://example.com/seite#abschnitt und example.com/#anker
        C#-Code, a#b, #-foo, #_ , #foo- Ende
        """
        // Nur `#foo` (das Minus am Ende gehört nicht dazu) und `#_` ist ohne Buchstaben kein Tag.
        #expect(NoteTextTags.tags(in: text) == ["foo"])
    }

    @Test func duplicatesIgnoreCaseAndKeepFirstSpelling() {
        #expect(NoteTextTags.tags(in: "#Tierarzt #tierarzt #TIERARZT #Futter") == ["Tierarzt", "Futter"])
    }

    @Test func typingFindsTokenAtCursorOnlyAtTagStart() {
        let text = "Fragen #tier"
        #expect(NoteTextTags.typing(in: text, cursor: 12) == .init(range: 7..<12, prefix: "tier"))
        #expect(NoteTextTags.typing(in: text, cursor: 9) == .init(range: 7..<12, prefix: "t"))
        #expect(NoteTextTags.typing(in: "a #", cursor: 3) == .init(range: 2..<3, prefix: ""))
        #expect(NoteTextTags.typing(in: text, cursor: 6) == nil)
        #expect(NoteTextTags.typing(in: "#tier-arzt x", cursor: 4) == .init(range: 0..<10, prefix: "tie"))
        #expect(NoteTextTags.typing(in: "x.de/#ank", cursor: 9) == nil)
        #expect(NoteTextTags.typing(in: "# Titel", cursor: 7) == nil)
    }

    @Test func completionReplacesTokenAndPlacesCursorAfterSpace() {
        let typing = NoteTextTags.typing(in: "Fragen #tie danach", cursor: 11)!
        let done = NoteTextTags.complete("Fragen #tie danach", typing: typing, with: "Tierarzt")
        #expect(done.text == "Fragen #Tierarzt danach")
        #expect(done.cursor == 17)
        let atEnd = NoteTextTags.complete("#ti", typing: NoteTextTags.typing(in: "#ti", cursor: 3)!, with: "tier")
        #expect(atEnd.text == "#tier " && atEnd.cursor == 6)
        let inserted = NoteTextTags.insert("Futter", into: "Notiz", at: 5)
        #expect(inserted.text == "Notiz #Futter " && inserted.cursor == 14)
    }

    @Test func suggestionsListExistingByCountThenNewLast() {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let notes = [
            LocalNote(body: "a", tags: ["Tierarzt", "Futter"], createdAt: now, updatedAt: now),
            LocalNote(body: "b", tags: ["tierarzt"], createdAt: now, updatedAt: now),
            LocalNote(body: "c", tags: ["Tierarzttermin"], createdAt: now, updatedAt: now),
            LocalNote(body: "d", tags: ["Tierheim"], createdAt: now, updatedAt: now, deletedAt: now),
        ]
        let counts = NoteTextTags.counts(in: notes)
        #expect(counts.map(\.tag) == ["Tierarzt", "Futter", "Tierarzttermin"])
        #expect(counts.map(\.count) == [2, 1, 1])
        let tier = NoteTextTags.suggestions(for: "tier", in: counts)
        #expect(tier.existing.map(\.tag) == ["Tierarzt", "Tierarzttermin"])
        #expect(tier.new == "tier")
        #expect(NoteTextTags.suggestions(for: "TIERARZT", in: counts).new == nil)
        #expect(NoteTextTags.suggestions(for: "12", in: counts).new == nil)
    }

    @Test func openingAnOldNoteChangesNothing() {
        var sync = NoteTextTags.Sync(text: "Alt #wichtig", field: ["Mac"])
        #expect(sync.update(text: "Alt #wichtig", field: ["Mac"]) == nil)
        // Andere Änderung am Text übernimmt den alten `#wichtig` nicht nachträglich.
        #expect(sync.update(text: "Alt #wichtig, ergänzt", field: ["Mac"]) == nil)
    }

    @Test func newlyTypedTagsAreAddedAndFieldOnlyTagsStay() {
        var sync = NoteTextTags.Sync(text: "Notiz", field: ["Mac", "Tierarzt"])
        #expect(sync.update(text: "Notiz #tierarzt #Futter", field: ["Mac", "Tierarzt"]) == ["Mac", "Tierarzt", "Futter"])
        // Weitertippen ersetzt den eigenen Zwischenstand, entfernt aber keinen Tag, der nur im Feld stand.
        var typing = NoteTextTags.Sync(text: "", field: ["tier"])
        #expect(typing.update(text: "#tier", field: ["tier"]) == nil)
        #expect(typing.update(text: "#tierarzt", field: ["tier"]) == ["tier", "tierarzt"])
        var partial = NoteTextTags.Sync(text: "", field: [])
        #expect(partial.update(text: "#tie", field: []) == ["tie"])
        #expect(partial.update(text: "#tierarzt", field: ["tie"]) == ["tierarzt"])
    }

    @Test func removingATextTagRemovesItOnlyIfTheTextOwnedIt() {
        var sync = NoteTextTags.Sync(text: "A #eins #zwei", field: ["eins", "drei"])
        #expect(sync.update(text: "A #zwei", field: ["eins", "drei"]) == ["drei"])
        // `#zwei` war beim Öffnen nur im Text (nie im Feld) und wird durch Löschen nicht zum Thema.
        #expect(sync.update(text: "A", field: ["drei"]) == nil)
    }
}
