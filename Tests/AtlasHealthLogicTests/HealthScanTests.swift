import Foundation
import Testing
@testable import AtlasHealthLogic

struct HealthScanTests {
    @Test func insurerMatchesRepeatedCodeToSelectedInvoice() throws {
        let first = HealthPosition(code: "1", text: "Beratung", amount: 12)
        let second = HealthPosition(code: "1", text: "Beratung", amount: 12)
        let context = HealthDecisionScan(payer: .insurer, invoices: [
            HealthInvoice(practice: "Praxis A", invoiceDay: "2026-03-04", positions: [first]),
            HealthInvoice(practice: "Praxis B", invoiceDay: "2026-03-05", positions: [second])
        ])
        let draft = try context.draft(.init(issuer: .barmenia, reference: "PKV-1", forwardShortfall: true,
                                              results: [.init(index: 2, paid: "5,50", reason: "Teilerstattung")]))
        #expect(draft.amounts == [second.id: "5,50"])
        #expect(draft.reasons == [second.id: "Teilerstattung"] && draft.forwards == nil)
    }

    @Test func decisionOnlyIncludesUnambiguousPayments() throws {
        let a = HealthPosition(code: "1", text: "Beratung", amount: 12)
        let b = HealthPosition(code: "5", text: "Untersuchung", amount: 20)
        let c = HealthPosition(code: "5", text: "Weitere Untersuchung", amount: 25)
        let context = HealthDecisionScan(payer: .beihilfe, invoices: [
            HealthInvoice(practice: "Testpraxis", invoiceDay: "2026-03-04", positions: [a, b, c])
        ])
        let draft = try context.draft(.init(issuer: .beihilfe, decisionDate: "2026-03-08", reference: "AB-7", forwardShortfall: false, results: [
            .init(index: 0, paid: "1", reason: nil), .init(index: 4, paid: "1", reason: nil),
            .init(index: 1, paid: "3,00", reason: nil), .init(index: 1, paid: "6,00", reason: nil),
            .init(index: 2, paid: "21,00", reason: nil), .init(index: 3, paid: "0", reason: "Rückfrage")
        ]))
        #expect(draft.amounts == [c.id: "0,00"] && draft.reasons[c.id] == "Rückfrage")
        #expect(draft.forwards == false && draft.reference == "AB-7")
        var header = ScannedDecision(issuer: .beihilfe, decisionDate: nil, reference: "AB-7", forwardShortfall: nil, results: [])
        #expect(try context.draft(header).reference == "AB-7")
        let insurer = HealthDecisionScan(payer: .insurer, invoices: context.invoices)
        #expect(throws: HealthError.self) { try insurer.draft(header) }
        header.results = [.init(index: 99, paid: "5", reason: nil)]
        #expect(throws: DocumentIntelligence.Failure.self) { try context.draft(header) }
    }
}
