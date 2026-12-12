import Foundation
import Testing
@testable import AtlasHealthLogic

@MainActor
struct HealthInvoiceScanTests {
    @Test func prefersTreatingPhysicianAndSkipsBillingOffice() async throws {
        func scan(practice: String, onBehalfOf: String? = nil) async throws -> HealthInvoiceDraft {
            let session = InvoiceToolDraft(catalog: nil)
            _ = try await PracticeTool(draft: session).call(arguments: .init(onBehalfOf: onBehalfOf, practice: practice))
            _ = try session.setDetails(.init())
            _ = try session.check(count: 1, total: "10,72")
            var row = HealthPositionDraft()
            row.code = "1"
            _ = try session.insert(row, at: 1, goae: true)
            return try session.result()
        }

        let name = "Dr. Erika Beispiel"
        let issuer = "PVS Berlin-Brandenburg-Hamburg"
        #expect(try await scan(practice: issuer, onBehalfOf: name).practice == name)
        #expect(try await scan(practice: "Absender im Briefkopf", onBehalfOf: name).practice == name)
        let uncertain = try await scan(practice: issuer)
        #expect(uncertain.practice == nil && uncertain.scanNote.contains("Praxis"))
        #expect(uncertain.positions.first?.code == "1")
    }

    @Test func validatesPrintedAmountsAndDatesBeforePrefill() async throws {
        let session = InvoiceToolDraft(catalog: nil)
        _ = try session.setPractice("Testpraxis")
        _ = try session.setDetails(.init(invoiceNumber: "A-7", invoiceDate: "2026-03-04", dueDate: "2026-02-31"))
        let tool = SpecialPositionTool(draft: session)
        _ = try await tool.call(arguments: .init(row: 1, kind: .goz, code: "0010", service: "Untersuchung mit Beratung",
                                                factor: "2,3", treatmentDate: "03.03.2026", amount: "1200.50 EUR"))
        _ = try await tool.call(arguments: .init(row: 2, kind: .expense, service: "Material", amount: "1,234"))
        _ = try session.check(count: 2, total: "0,00")
        let draft = try session.result()
        #expect(draft.treatmentDay == "2026-03-03" && draft.dueDay == nil)
        #expect(!draft.goaeRowIDs.contains(draft.positions[0].id) && draft.positions[0].code == "0010")
        #expect(draft.positions[0].amount == "1200,50" && draft.total == nil)
        #expect(draft.number == "A-7" && draft.positions[0].isValid)
        #expect(!draft.positions[1].isValid && draft.positions[1].amount.isEmpty)
        #expect(draft.scanNote.contains("Position 2") && draft.scanNote.contains("Rechnungsbetrag"))
    }

    @Test func refusesGapsConflictsAndExtraRows() throws {
        let session = InvoiceToolDraft(catalog: nil)
        _ = try session.setPractice(nil)
        _ = try session.setDetails(.init())
        var row = HealthPositionDraft()
        row.code = "7"
        _ = try session.insert(row, at: 2, goae: true)
        _ = try session.check(count: 2, total: "1.200,50")
        #expect(!session.complete)
        #expect(throws: DocumentIntelligence.Failure.self) { try session.result() }
        row.factor = "3,5"
        for index in [0, 2, 3] {
            #expect(throws: DocumentIntelligence.Failure.self) { try session.insert(row, at: index, goae: true) }
        }
        _ = try session.insert(row, at: 1, goae: true)
        #expect(try session.result().total == Decimal(string: "1200.50"))
    }
}
