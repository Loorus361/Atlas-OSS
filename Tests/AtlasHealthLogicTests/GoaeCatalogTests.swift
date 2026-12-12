import Foundation
import FoundationModels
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

    @Test @MainActor func scanKeepsEachCodeFactorAndDateTogetherAcrossConcurrentCalls() async throws {
        let session = InvoiceToolDraft(catalog: Self.bundled)
        let tool = GoaePositionTool(draft: session)
        _ = try await PracticeTool(draft: session).call(arguments: .init(practice: "Testpraxis"))
        _ = try await InvoiceDetailsTool(draft: session).call(arguments: .init(
            invoiceNumber: "A-7", invoiceDate: "2026-03-04", treatmentDate: "2026-03-02", dueDate: "2026-04-04"))
        let seventh = try GoaePositionTool.Arguments(GeneratedContent(json: """
            {"row":2,"code":"GOÄ 7","factor":"2,300 x","treatmentDate":"03.03.2026"}
            """))
        let calls: [GoaePositionTool.Arguments] = [
            .init(row: 3, code: "375", factor: "2,3"), seventh, .init(row: 1, code: "1", factor: "2,3"),
            .init(row: 4, code: "1", factor: "1,0", treatmentDate: "2026-03-04"), seventh
        ]
        try await withThrowingTaskGroup(of: Void.self) { group in
            for input in calls { group.addTask { _ = try await tool.call(arguments: input) } }
            try await group.waitForAll()
        }
        _ = try await InvoiceCheckTool(draft: session).call(arguments: .init(positionCount: 4, total: "47,55 EUR"))
        let draft = try session.result()
        let rows = draft.positions
        #expect(draft.practice == "Testpraxis" && draft.number == "A-7")
        #expect(draft.invoiceDay == "2026-03-04" && draft.treatmentDay == "2026-03-02" && draft.dueDay == "2026-04-04")
        #expect(rows.map(\.code) == ["1", "7", "375", "1"])
        #expect(rows.map(\.day) == [nil, "2026-03-03", nil, "2026-03-04"])
        #expect(rows.allSatisfy { $0.text == Self.bundled.entry(code: $0.code)?.positionText })
        #expect(rows.map(\.amount) == ["10,72", "21,45", "10,72", "4,66"])
        #expect(rows.compactMap(\.position).reduce(Decimal.zero) { $0 + $1.amount } == draft.total)
        var correction = rows[1]
        correction.setFactor("3,5", catalog: Self.bundled)
        #expect(correction.amount == "32,64")
        correction.amount = "24,00"
        correction.setFactor("2,3", catalog: Self.bundled)
        #expect(correction.amount == "24,00")
    }

    @Test @MainActor func scanDoesNotApplyAnIndividualGoaeFeeToOtherCharges() async throws {
        let session = InvoiceToolDraft(catalog: Self.bundled)
        _ = try session.setPractice(nil)
        _ = try session.setDetails(.init())
        _ = try session.check(count: 5, total: nil)
        let tool = SpecialPositionTool(draft: session)
        _ = try await tool.call(arguments: .init(row: 1, kind: .multiple, code: "1", service: "Zweimal", factor: "2,3", amount: "21,44"))
        _ = try await tool.call(arguments: .init(row: 2, kind: .deduction, code: "7", service: "Minderung", factor: "2,3", amount: "-5,00"))
        _ = try await tool.call(arguments: .init(row: 3, kind: .expense, service: "Material", amount: "12,34"))
        _ = try await tool.call(arguments: .init(row: 4, kind: .other, code: "7", service: "Falsch", factor: "2,3", amount: "49,34"))
        _ = try await GoaePositionTool(draft: session).call(arguments: .init(row: 5, code: "7"))
        let items = try session.result().positions
        #expect(items.map(\.amount) == ["21,44", "-5,00", "12,34", "21,45", ""])
        #expect(items.prefix(3).allSatisfy { $0.suggestedAmount == nil })
        #expect(items[4].factor.isEmpty && !items[4].isValid)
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
