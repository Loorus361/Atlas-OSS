import Foundation
import Testing
@testable import AtlasHealthLogic

/// Der mitgelieferte Katalog und die Suche. Die Beträge sind mit den amtlichen Formeln nachgerechnet.
struct GoaeCatalogTests {
    private static let bundled: GoaeCatalog = {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "AtlasHealth/Resources/goae-katalog.json")
        return try! GoaeCatalog(json: Data(contentsOf: file))
    }()

    @Test func exactCodeComesFirst() throws {
        let results = Self.bundled.search("3")
        #expect(results.first?.code == "3")
        #expect(results.dropFirst().first?.code.hasPrefix("3") == true)
        #expect(Self.bundled.search("k 1").first?.code == "K 1")
    }

    @Test func searchFoldsCaseAndUmlauts() {
        #expect(Self.bundled.search("rontgen").contains { $0.text.contains("Röntgen") })
        #expect(Self.bundled.search("BLUTENTNAHME").contains { $0.code == "250" })
        #expect(Self.bundled.search("   ").isEmpty)
    }

    @Test func wordsMatchInAnyOrderAndTextBeatsNotes() {
        #expect(Self.bundled.search("Fernsprecher Beratung").first?.code == "1")
        let inNote = GoaeEntry(code: "1", text: "Beratung", section: "B", sectionTitle: "", rate: .standard, notes: ["Mit Sonographie"])
        let inText = GoaeEntry(code: "2", text: "Sonographie", section: "B", sectionTitle: "", rate: .standard, notes: [])
        #expect(GoaeCatalog(entries: [inNote, inText]).search("sonographie").map(\.code) == ["2", "1"])
    }

    @Test func feesFollowTheOfficialFormula() throws {
        let three = try #require(Self.bundled.search("3").first)
        #expect(three.rate == .standard)
        #expect(three.fee(factor: 1) == Decimal(string: "8.74"))
        #expect(three.fee(factor: three.rate.regularFactor) == Decimal(string: "20.11"))
        #expect(three.fee(factor: three.rate.maximumFactor) == Decimal(string: "30.60"))
    }

    @Test func specialRatesAndInheritedPoints() throws {
        func entry(_ code: String) throws -> GoaeEntry { try #require(Self.bundled.search(code).first { $0.code == code }) }
        #expect(try entry("250").rate == .reduced)
        #expect(try entry("3501").rate == .lab)
        #expect(try entry("437").rate == .lab)
        #expect(try entry("A").rate == .single)
        #expect(try entry("441").fee(factor: 1) == nil)
        // Katalogziffer ohne eigene Punktzahl erbt sie vom Gruppenkopf.
        #expect(try entry("4020").points == 250)
    }

    @Test func codeBringsTextAndFactorButKeepsOwnInput() {
        var draft = HealthPositionDraft()
        draft.setCode("1", catalog: Self.bundled)
        #expect(draft.text.hasPrefix("Beratung"))
        #expect(draft.factor == "2,3")
        // Weiter tippen: Vorschläge folgen der Ziffer.
        draft.setCode("3501", catalog: Self.bundled)
        #expect(draft.factor == "1,15")
        // Eigene Eingaben bleiben, auch wenn die Ziffer danach unbekannt ist.
        draft.text = "Eigene Leistung"; draft.factor = "2,8"
        draft.setCode("1", catalog: Self.bundled)
        draft.setCode("9999", catalog: Self.bundled)
        #expect(draft.text == "Eigene Leistung")
        #expect(draft.factor == "2,8")
    }

    @Test func longOfficialTextsStillFitAPosition() throws {
        let entry = try #require(Self.bundled.entry(code: "30"))
        #expect(entry.text.utf8.count > 500)
        #expect(entry.positionText.utf8.count <= 500)
        var invoice = HealthInvoice(practice: "Dr. Test", invoiceDay: "2026-11-03", positions: [])
        invoice.positions = [HealthPosition(code: "30", text: entry.positionText, amount: 10)]
        try HealthValidation.invoice(invoice)
    }

    @Test func factorStepsStayInRange() {
        var draft = HealthPositionDraft()
        draft.stepFactor(up: true, catalog: nil)
        #expect(draft.factor == "1,0")
        draft.stepFactor(up: false, catalog: nil)
        #expect(draft.factor == "1,0")
        draft.factor = "2,3"
        draft.stepFactor(up: true, catalog: nil)
        #expect(draft.factor == "2,4")
        draft.factor = "10"
        draft.stepFactor(up: true, catalog: nil)
        #expect(draft.factor == "10,0")
    }

    @Test func dueDaySuggestionIsOneMonthLater() throws {
        let january = try HealthDay.date("2026-01-31")
        #expect(HealthDay.string(HealthDay.oneMonth(after: january)) == "2026-02-28")
    }

    @Test func amountFollowsCodeAndFactorUntilOwnInput() {
        var draft = HealthPositionDraft()
        draft.setCode("1", catalog: Self.bundled)
        #expect(draft.amount == "10,72")
        draft.setFactor("3,5", catalog: Self.bundled)
        #expect(draft.amount == "16,32")
        // Halbfertige Eingabe lässt den Betrag stehen und bricht das Mitrechnen nicht ab.
        draft.setFactor("2,", catalog: Self.bundled)
        #expect(draft.amount == "16,32")
        draft.setFactor("2,3", catalog: Self.bundled)
        #expect(draft.amount == "10,72")
        draft.amount = "12,00"
        draft.setFactor("3,5", catalog: Self.bundled)
        #expect(draft.amount == "12,00")
    }

    @Test func savedAmountsStayWhenTheFormOpens() {
        var draft = HealthPositionDraft(HealthPosition(code: "1", text: "Beratung", factor: 2, amount: 9))
        #expect(draft.amount == "9,00")
        draft.setFactor("2,3", catalog: Self.bundled)
        #expect(draft.amount == "9,00")
    }

    @Test func factorWheelReachesLabAndKeepsUnusualValues() {
        let plain = HealthPositionDraft.factorChoices(including: "")
        #expect(plain.first == "1,0" && plain.last == "10,0")
        #expect(plain.contains("1,15") && plain.contains("2,3"))
        #expect(HealthPositionDraft.factorChoices(including: "12,5").last == "12,5")
    }

    @Test func notesAcrossTheWholeRowAreKept() throws {
        let laser = try #require(Self.bundled.entry(code: "441"))
        #expect(laser.notes.contains { $0.contains("100 v.H.") })
        let lab = try #require(Self.bundled.entry(code: "437"))
        #expect(lab.notes.contains { $0.contains("Abschnitt M") })
    }
}
