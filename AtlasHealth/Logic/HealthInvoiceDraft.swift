import Foundation

/// Vorschlag aus einem gescannten Beleg. Alles optional: Was nicht sicher erkannt wird, bleibt leer statt geraten.
struct HealthInvoiceDraft: Equatable, Sendable {
    var goaeRowIDs: Set<UUID> = []
    var practice: String?
    var invoiceDay: String?
    var treatmentDay: String?
    var number: String?
    var dueDay: String?
    /// Rechnungsbetrag laut Beleg, zur Prüfung gegen die Summe der Positionen.
    var total: Decimal?
    /// Katalogbeträge bleiben Vorschläge, damit sie einer Korrektur von Ziffer oder Faktor folgen.
    var positions: [HealthPositionDraft] = []

    var scanNote: String {
        let count = positions.count
        let incomplete = positions.enumerated().compactMap { $1.isValid ? nil : String($0 + 1) }
        var parts = ["Apple Private Cloud Compute", count == 1 ? "1 Position" : "\(count) Positionen"]
        if practice == nil { parts.append("Praxis nicht eindeutig erkannt. Bitte prüfen oder ergänzen.") }
        if !incomplete.isEmpty {
            let label = incomplete.count == 1 ? "Position" : "Positionen"
            parts.append("Bitte \(label) \(incomplete.prefix(5).joined(separator: ", "))\(incomplete.count > 5 ? " …" : "") ergänzen.")
        }
        if total == nil { parts.append("Bitte den Rechnungsbetrag vom Beleg eintragen.") }
        if practice != nil && incomplete.isEmpty && total != nil { parts.append("Bitte prüfen.") }
        return parts.joined(separator: " · ")
    }
}
