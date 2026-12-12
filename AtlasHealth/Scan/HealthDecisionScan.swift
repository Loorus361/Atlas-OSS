import Foundation
import FoundationModels

struct HealthDecisionDraft: Sendable {
    var day: Date?
    var reference: String?
    var forwards: Bool?
    var amounts: [UUID: String] = [:]
    var reasons: [UUID: String] = [:]
}

@Generable
struct ScannedDecision: Sendable {
    @Generable
    enum Issuer: Sendable { case beihilfe, barmenia, unknown }

    @Guide(description: "Tatsächlicher Absender laut Briefkopf. BarmeniaGothaer zählt als Barmenia.")
    var issuer: Issuer
    var decisionDate: String?
    var reference: String?
    @Guide(description: "Nur bei Beihilfe: false bei Rückfrage oder erneuter Einreichung, true bei endgültiger Kürzung")
    var forwardShortfall: Bool?
    var results: [Item]

    @Generable
    struct Item: Sendable {
        @Guide(description: "Laufende Nummer aus der Vergleichsliste, nicht die GOÄ-Ziffer")
        var index: Int
        @Guide(description: "Tatsächlich erstatteter Eurobetrag dieser Position, auch 0 bei Ablehnung")
        var paid: String
        var reason: String?
    }
}

/// Nur die gewählten Rechnungen. Die laufende Nummer gilt genau für diesen Scan, UUIDs bleiben lokal.
struct HealthDecisionScan: Equatable, Sendable {
    let payer: HealthPayer
    let invoices: [HealthInvoice]

    private var positions: [HealthPosition] { invoices.flatMap(\.positions) }

    private var comparison: String {
        var index = 0
        return invoices.map { invoice in
            let rows = invoice.positions.map { p in
                index += 1
                return "[\(index)] \(p.day ?? invoice.treatmentDay ?? "–") | \(p.code ?? "–") | \(p.text) | \(HealthText.moneyInput(p.amount))"
            }
            return (["Rechnung \(invoice.number ?? "–") vom \(invoice.invoiceDay), \(invoice.practice)"] + rows).joined(separator: "\n")
        }.joined(separator: "\n")
    }

    func draft(_ output: ScannedDecision) throws -> HealthDecisionDraft {
        guard (payer == .beihilfe && output.issuer == .beihilfe) || (payer == .insurer && output.issuer == .barmenia) else {
            throw HealthError.invalid("Der Kostenträger ist unklar oder passt nicht zur Auswahl. Bitte prüfen oder von Hand erfassen.")
        }
        let date = HealthScanField.day(output.decisionDate).flatMap { try? HealthDay.date($0) }
        var draft = HealthDecisionDraft(day: date.flatMap { $0 <= .now ? $0 : nil },
                                        reference: HealthScanField.text(output.reference, max: 100),
                                        forwards: payer == .beihilfe ? output.forwardShortfall : nil)
        let list = positions
        for (index, matches) in Dictionary(grouping: output.results, by: \.index) {
            guard matches.count == 1, let match = matches.first, index > 0, index <= list.count,
                  let amount = HealthScanField.money(match.paid) else { continue }
            let p = list[index - 1]
            guard amount >= min(0, p.amount), amount <= max(0, p.amount) else { continue }
            draft.amounts[p.id] = HealthText.moneyInput(amount)
            draft.reasons[p.id] = HealthScanField.text(match.reason)
        }
        if draft.amounts.isEmpty {
            guard output.results.isEmpty, draft.day != nil || draft.reference != nil else {
                throw DocumentIntelligence.Failure.unreadable
            }
        }
        return draft
    }

    @concurrent
    func read(_ scan: HealthDocumentReader.Scan) async throws -> HealthDecisionDraft {
        let output = try await DocumentIntelligence.read(ScannedDecision.self, task: """
            Lies den tatsächlichen Absender des Bescheids aus dem Briefkopf, Datum, Geschäftszeichen und Erstattungen.
            Ordne nur eindeutig identifizierte Leistungen der Vergleichsliste zu. Keine Summen verteilen.
            Bei unklarem Bezug Ergebnisse leer lassen. Kürzungsgrund wörtlich.
            Vergleichsliste [Nummer] Behandlungstag | Ziffer | Leistung | Rechnungsbetrag:
            \(comparison)
            """, images: scan.images)
        return try draft(output)
    }
}
