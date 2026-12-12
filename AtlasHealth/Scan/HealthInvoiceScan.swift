import Foundation
import FoundationModels

/// Strengere Eingangsprüfung als bei der Tastatureingabe. „1,234“ darf nicht zu 1234 Euro werden.
enum HealthScanField {
    static func text(_ input: String?, max: Int = 500) -> String? {
        guard let value = healthOptionalText(input), value.utf8.count <= max else { return nil }
        return value
    }

    static func day(_ input: String?) -> String? {
        guard let value = text(input, max: 10) else { return nil }
        if (try? HealthDay.date(value)) != nil { return value }
        guard value.wholeMatch(of: /[0-9]{1,2}\.[0-9]{1,2}\.[0-9]{4}/) != nil else { return nil }
        let parts = value.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let key = String(format: "%04d-%02d-%02d", parts[2], parts[1], parts[0])
        return (try? HealthDay.date(key)) == nil ? nil : key
    }

    static func factor(_ input: String?) -> Decimal? {
        guard let raw = text(input, max: 24),
              let match = raw.wholeMatch(of: /([0-9]{1,2}(?:[.,][0-9]{1,2}0*)?)\s*[xX×]?/),
              let value = Decimal(string: match.1.replacingOccurrences(of: ",", with: "."), locale: Locale(identifier: "en_US_POSIX")),
              (try? HealthValidation.factor(value)) != nil else { return nil }
        return value
    }

    static func money(_ input: String?) -> Decimal? {
        guard let input = text(input, max: 32) else { return nil }
        let raw = input.replacing(/(?i)(?:^(?:EUR|€)\s*|\s*(?:EUR|€)$)/, with: "")
        guard raw.wholeMatch(of: /[-−]?(?:[0-9]+(?:[,.][0-9]{1,2})?|[0-9]{1,3}(?:\.[0-9]{3})+,[0-9]{2})/) != nil,
              let value = HealthText.parseMoney(raw),
              (try? HealthValidation.money(value, allowNegative: true, allowZero: true)) != nil else { return nil }
        return value
    }
}

/// Nur für die Vorschau. Die eigentlichen Formularfelder ändern sich erst nach dem letzten Aufruf.
struct InvoiceScanProgress: Sendable {
    let expected: Int?
    let rows: [Int: HealthPositionDraft]
}

/// Eine Instanz je Scan. Auch gleichzeitig eintreffende Aufrufe ändern immer eine ganze Zeile.
@MainActor
final class InvoiceToolDraft {
    typealias ProgressHandler = @MainActor @Sendable (InvoiceScanProgress) -> Void
    let catalog: GoaeCatalog?
    private let progress: ProgressHandler
    private var draft = HealthInvoiceDraft()
    private var hasPractice = false
    private var hasDetails = false
    private var expected: Int?
    private var rows: [Int: HealthPositionDraft] = [:]
    private var retries = 0

    init(catalog: GoaeCatalog?, progress: @escaping ProgressHandler = { _ in }) {
        self.catalog = catalog
        self.progress = progress
    }

    var complete: Bool { hasPractice && hasDetails && expected == rows.count }

    func setPractice(_ name: String?) throws -> String {
        try Task.checkCancellation()
        let value = HealthScanField.text(name, max: 200)
        if hasPractice { return try repeatCall(matching: draft.practice == value) }
        hasPractice = true
        draft.practice = value
        return status()
    }

    func setDetails(_ input: InvoiceDetailsTool.Arguments) throws -> String {
        try Task.checkCancellation()
        var updated = draft
        updated.number = HealthScanField.text(input.invoiceNumber, max: 100)
        updated.invoiceDay = HealthScanField.day(input.invoiceDate)
        updated.treatmentDay = HealthScanField.day(input.treatmentDate)
        updated.dueDay = HealthScanField.day(input.dueDate)
        if hasDetails { return try repeatCall(matching: updated == draft) }
        hasDetails = true
        draft = updated
        return status()
    }

    func insert(_ position: HealthPositionDraft, at index: Int, goae: Bool) throws -> String {
        try Task.checkCancellation()
        guard index >= 1, index <= (expected ?? 300) else { throw DocumentIntelligence.Failure.inconsistentRows }
        if let prior = rows[index] {
            var copy = position
            copy.id = prior.id
            return try repeatCall(matching: prior == copy && draft.goaeRowIDs.contains(prior.id) == goae)
        }
        rows[index] = position
        if goae { draft.goaeRowIDs.insert(position.id) }
        return status()
    }

    func check(count: Int, total: String?) throws -> String {
        try Task.checkCancellation()
        let amount = HealthScanField.money(total).flatMap { $0 > 0 ? $0 : nil }
        guard (0...300).contains(count), (rows.keys.max() ?? 0) <= count else {
            throw DocumentIntelligence.Failure.inconsistentRows
        }
        if let expected { return try repeatCall(matching: expected == count && amount == draft.total) }
        expected = count
        draft.total = amount
        return status()
    }

    private func repeatCall(matching: Bool) throws -> String {
        retries += 1
        guard matching && retries <= 6 else { throw DocumentIntelligence.Failure.inconsistentRows }
        return "Schon erfasst. " + status()
    }

    private func status() -> String {
        progress(.init(expected: expected, rows: rows))
        guard let expected else { return "Erfasst. Nach allen Zeilen checkInvoice aufrufen." }
        if let missing = (0..<expected).first(where: { rows[$0 + 1] == nil }) {
            return "Zeile \(missing + 1) fehlt noch."
        }
        if !hasPractice { return "setPractice fehlt noch." }
        if !hasDetails { return "setInvoiceDetails fehlt noch." }
        return "Vollständig. Antworte nur OK."
    }

    func result() throws -> HealthInvoiceDraft {
        try Task.checkCancellation()
        // Eindeutige Indizes innerhalb 1...expected und gleiche Anzahl garantieren lückenlose Reihenfolge.
        guard complete else { throw DocumentIntelligence.Failure.inconsistentRows }
        guard draft.total != nil || rows.values.contains(where: {
            !$0.code.isEmpty || !$0.text.isEmpty || !$0.amount.isEmpty
        }) else { throw DocumentIntelligence.Failure.unreadable }
        var result = draft
        result.treatmentDay = draft.treatmentDay ?? rows.values.compactMap(\.day).min()
        result.positions = rows.sorted { $0.key < $1.key }.map { _, item in
            var row = item
            if row.day == result.treatmentDay { row.day = nil }
            return row
        }
        return result
    }
}

private extension SessionPropertyValues {
    @SessionPropertyEntry var invoiceComplete: Bool = false
}

private struct InvoiceProfile: LanguageModelSession.DynamicProfile {
    let model: PrivateCloudComputeLanguageModel
    let draft: InvoiceToolDraft
    @SessionProperty(\.invoiceComplete) var complete

    var body: some LanguageModelSession.DynamicProfile {
        Profile {
            Instructions { DocumentIntelligence.instructions }
            PracticeTool(draft: draft)
            InvoiceDetailsTool(draft: draft)
            GoaePositionTool(draft: draft)
            SpecialPositionTool(draft: draft)
            InvoiceCheckTool(draft: draft)
        }
        .model(model)
        .toolCallingMode(complete ? .disallowed : .required)
        .onToolOutput { complete = await draft.complete }
    }
}

extension HealthDocumentReader.Scan {
    @concurrent
    func invoice(progress: @escaping InvoiceToolDraft.ProgressHandler = { _ in }) async throws -> HealthInvoiceDraft {
        try await DocumentIntelligence.withPCC(images: images) { model in
            guard model.capabilities.contains(.toolCalling), model.capabilities.contains(.vision) else {
                throw DocumentIntelligence.Failure.unsupported
            }
            let draft = await InvoiceToolDraft(catalog: try? GoaeCatalog.bundled.get(), progress: progress)
            let session = LanguageModelSession(profile: InvoiceProfile(model: model, draft: draft))
            _ = try await session.respond {
                """
                Übertrage die Arztrechnung ausschließlich mit den Werkzeugen. Rufe setPractice und
                setInvoiceDetails je einmal auf, auch bei unbekannten Feldern. Lies die Spaltenüberschriften.
                Nummeriere die Leistungszeilen über alle Seiten ab 1 lückenlos in Druckreihenfolge.
                Pro Zeile genau ein Aufruf, auch bei gleicher Ziffer. Keine Summen oder Überträge als Zeilen.
                Übertrage Ziffer, Faktor und Behandlungstag zusammen aus derselben Zeile. Beachte Datumsgruppen.
                Verwechsle die Ziffer nicht mit Anzahl, Faktor oder Preis. Nie rechnen oder aus Beträgen ableiten.
                Rufe zuletzt checkInvoice mit der Zahl der gedruckten Positionen und der abgedruckten Endsumme auf.
                Nach vollständiger Erfassung antworte nur OK.
                """
                for page in images { Attachment(page) }
            }
            return try await draft.result()
        }
    }
}
