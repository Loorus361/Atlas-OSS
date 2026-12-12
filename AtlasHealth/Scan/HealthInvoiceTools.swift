import Foundation
import FoundationModels

struct PracticeTool: FoundationModels.Tool {
    let name = "setPractice"
    let description = """
        Suche auch unterhalb des Briefkopfs nach „Die Rechnungsstellung erfolgt im Auftrag von“ oder „im Namen von“.
        Die dort genannte Ärztin, der Arzt oder die Praxis hat Vorrang. Abrechnungsstellen wie PVS, Zahlungsempfänger,
        Patienten und Anschriften weglassen. Bei Unklarheit leer lassen.
        """
    let draft: InvoiceToolDraft
    @Generable struct Arguments {
        @Guide(description: "Nur der Name des medizinischen Auftraggebers nach dem Auftragshinweis, auch in der Folgezeile")
        var onBehalfOf: String?
        @Guide(description: "Name der behandelnden Praxis, Klinik oder Person, wenn direkt ausgewiesen")
        var practice: String?
    }

    private func provider(_ candidate: String?) -> String? {
        guard let name = HealthScanField.text(candidate, max: 200) else { return nil }
        let lower = name.lowercased()
        guard !lower.contains(/\bpvs\b|verrechnungsstelle|abrechnungsstelle/) else { return nil }
        return name
    }

    func call(arguments: Arguments) async throws -> String {
        try await draft.setPractice(provider(arguments.onBehalfOf) ?? provider(arguments.practice))
    }
}

struct InvoiceDetailsTool: FoundationModels.Tool {
    let name = "setInvoiceDetails"
    let description = "Rechnungsnummer, Rechnungsdatum, erster Behandlungstag und ausdrücklich genanntes Zahlungsziel."
    let draft: InvoiceToolDraft
    @Generable struct Arguments {
        var invoiceNumber: String?
        var invoiceDate: String?
        var treatmentDate: String?
        var dueDate: String?
    }

    func call(arguments: Arguments) async throws -> String {
        try await draft.setDetails(arguments)
    }
}

struct GoaePositionTool: FoundationModels.Tool {
    let name = "setGoaePosition"
    let description = "Eine einzelne GOÄ-Leistung. Nur Ziffer, Steigerungsfaktor und Behandlungstag der Zeile. Atlas berechnet die Gebühr."
    let draft: InvoiceToolDraft
    @Generable struct Arguments {
        @Guide(description: "Fortlaufende Zeile ab 1 über alle Seiten")
        var row: Int
        @Guide(description: "Gedruckte GOÄ-Ziffer inklusive Buchstaben, auch einstellige Ziffern")
        var code: String
        @Guide(description: "Nur aus der Spalte Faktor, z. B. 2,3. Wenn unleserlich leer lassen")
        var factor: String?
        var treatmentDate: String?
    }

    func call(arguments: Arguments) async throws -> String {
        let catalog = draft.catalog
        let code = (HealthScanField.text(arguments.code, max: 30) ?? "")
            .replacing(/(?i)^goä\s*(?:nr\.?)?\s*/, with: "")
        var position = HealthPositionDraft()
        position.day = HealthScanField.day(arguments.treatmentDate)
        position.factor = HealthScanField.factor(arguments.factor).map(HealthText.factorInput) ?? ""
        if let entry = catalog?.entry(code: code), !position.factor.isEmpty {
            position.setCode(entry.code, catalog: catalog)
        } else {
            // setCode würde bei fehlendem Faktor den Regelsatz vorschlagen. Beim Scan nie raten.
            position.code = code
            position.text = catalog?.entry(code: code)?.positionText ?? ""
        }
        return try await draft.insert(position, at: arguments.row, goae: true)
    }
}

struct SpecialPositionTool: FoundationModels.Tool {
    let name = "setSpecialPosition"
    let description = "Eine GOZ-Zeile, Mehrfachleistung, Auslage, Minderung oder nicht berechenbare Leistung. Keine normale GOÄ-Einzelleistung."
    let draft: InvoiceToolDraft
    @Generable enum Kind { case goz, multiple, expense, deduction, other }
    @Generable struct Arguments {
        @Guide(description: "Fortlaufende Zeile ab 1 über alle Seiten")
        var row: Int
        var kind: Kind
        var code: String?
        var service: String
        var factor: String?
        var treatmentDate: String?
        @Guide(description: "Gedruckter Endbetrag dieser Zeile mit Vorzeichen, unverändert. Niemals multiplizieren.")
        var amount: String?
    }

    func call(arguments: Arguments) async throws -> String {
        let raw = HealthScanField.text(arguments.code, max: 30) ?? ""
        let code = raw.replacing(/(?i)^go[äz]\s*(?:nr\.?)?\s*/, with: "")
        let amount = HealthScanField.money(arguments.amount)
        let isDental = arguments.kind == .goz || raw.lowercased().hasPrefix("goz")
        if !isDental, arguments.kind == .other, (amount ?? 0) >= 0,
           draft.catalog?.entry(code: code)?.points != nil {
            return try await GoaePositionTool(draft: draft).call(arguments: .init(
                row: arguments.row, code: code, factor: arguments.factor, treatmentDate: arguments.treatmentDate))
        }
        var position = HealthPositionDraft()
        position.code = code
        position.text = HealthScanField.text(arguments.service) ?? ""
        position.day = HealthScanField.day(arguments.treatmentDate)
        position.factor = HealthScanField.factor(arguments.factor).map(HealthText.factorInput) ?? ""
        if let amount, amount != 0, arguments.kind != .deduction || amount < 0 {
            position.amount = HealthText.moneyInput(amount)
        }
        return try await draft.insert(position, at: arguments.row, goae: !isDental && arguments.kind == .multiple)
    }
}

struct InvoiceCheckTool: FoundationModels.Tool {
    let name = "checkInvoice"
    let description = "Abschlusskontrolle über alle Seiten. Anzahl der Leistungszeilen einschließlich Sonderposten und gedruckter Rechnungsendbetrag."
    let draft: InvoiceToolDraft
    @Generable struct Arguments {
        var positionCount: Int
        var total: String?
    }

    func call(arguments: Arguments) async throws -> String {
        try await draft.check(count: arguments.positionCount, total: arguments.total)
    }
}
