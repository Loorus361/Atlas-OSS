import Foundation
import Observation

/// Zustand des Bereichs Gesundheit für Mac und iPhone. Abgeleitete Stände kommen aus `HealthLedger`.
@MainActor @Observable
final class HealthModel {
    let store: HealthStore?
    private(set) var loadError: String?
    private(set) var today: String
    private(set) var invoices: [HealthInvoice] = []
    private(set) var submissions: [HealthSubmission] = []
    private(set) var decisions: [HealthDecision] = []
    private(set) var bonusYears: [HealthBonusYear] = []
    private(set) var statuses: [HealthInvoiceStatus] = []
    private(set) var tasks: [HealthTask] = []
    var onCommit: (() -> Void)?
    /// Jede Änderung des lokalen Stands (eigene Einträge, Abgleich, Tageswechsel), z. B. für Erinnerungen.
    @ObservationIgnored var onStateChange: (() -> Void)?
    /// Sachlicher Hinweis, z. B. eine vom Server abgelehnte Änderung.
    var notice: String?
    @ObservationIgnored private var observation: Task<Void, Never>?

    init(store: HealthStore?, loadError: String? = nil, now: Date = .now) {
        self.store = store; self.loadError = loadError; today = HealthDay.string(now)
        guard let store else { return }
        do { apply(try store.snapshot()) } catch { self.loadError = error.localizedDescription }
        observation = Task { [weak self] in
            do {
                for try await snapshot in store.observe() {
                    guard !Task.isCancelled else { return }
                    self?.apply(snapshot)
                }
            } catch { self?.loadError = error.localizedDescription }
        }
    }
    deinit { observation?.cancel() }

    static func makeDefault() -> HealthModel {
        do { return try HealthModel(store: HealthStore(HealthDatabase.open(at: HealthDatabase.defaultURL()))) }
        catch { return HealthModel(store: nil, loadError: error.localizedDescription) }
    }

    var ledger: HealthLedger { HealthLedger(invoices: invoices, submissions: submissions, decisions: decisions) }
    func invoice(_ id: UUID) -> HealthInvoice? { invoices.first { $0.id == id } }
    func status(_ id: UUID) -> HealthInvoiceStatus? { statuses.first { $0.id == id } }
    func submissions(for invoiceID: UUID) -> [HealthSubmission] { submissions.filter { $0.invoiceIDs.contains(invoiceID) } }
    func decisions(for invoiceID: UUID) -> [HealthDecision] {
        decisions.filter { $0.results.contains { $0.invoiceID == invoiceID } }
    }
    func bonus(year: Int) -> HealthBonusYear? { bonusYears.first { $0.year == year } }
    func bonusVerdict(year: Int) -> HealthBonusVerdict {
        HealthBonusVerdict.evaluate(year: year, ledger: ledger, bonus: bonus(year: year))
    }
    /// Praxen früherer Rechnungen, zuletzt verwendete zuerst.
    var practices: [String] {
        var seen = Set<String>(), result: [String] = []
        for invoice in invoices.sorted(by: { $0.invoiceDay > $1.invoiceDay }) where seen.insert(invoice.practice.lowercased()).inserted {
            result.append(invoice.practice)
        }
        return result
    }
    /// Summe über alle Rechnungen je Kostenträger.
    func amounts(_ payer: HealthPayer) -> HealthAmounts {
        statuses.reduce(HealthAmounts()) { $0 + ($1.amounts[payer] ?? HealthAmounts()) }
    }
    var outstanding: Decimal { statuses.reduce(Decimal(0)) { $0 + $1.total.outstanding } }

    private func apply(_ snapshot: HealthSnapshot) {
        invoices = snapshot.invoices.sorted { ($0.invoiceDay, $0.id.uuidString) > ($1.invoiceDay, $1.id.uuidString) }
        submissions = snapshot.submissions.sorted { ($0.day, $0.id.uuidString) > ($1.day, $1.id.uuidString) }
        decisions = snapshot.decisions.sorted { ($0.day, $0.id.uuidString) > ($1.day, $1.id.uuidString) }
        bonusYears = snapshot.bonusYears.sorted { $0.year > $1.year }
        loadError = snapshot.errors.isEmpty ? nil : snapshot.errors.joined(separator: "\n")
        derive()
    }
    private func derive() {
        let ledger = ledger
        statuses = invoices.map(ledger.status)
        tasks = ledger.tasks(today: today)
        onStateChange?()
    }
    func refreshDay(now: Date = .now) {
        let day = HealthDay.string(now)
        guard day != today else { return }
        today = day
        derive()
    }

    private func commit<T>(_ action: (HealthStore) throws -> T) throws -> T {
        guard let store else { throw HealthError.invalid(loadError ?? "Gesundheitsspeicher nicht verfügbar.") }
        let result = try action(store)
        onCommit?()
        do { apply(try store.snapshot()) } catch { loadError = error.localizedDescription }
        return result
    }
    func saveInvoice(_ invoice: HealthInvoice, basedOn: HealthInvoice? = nil) throws {
        try commit { try $0.saveInvoice(invoice, basedOn: basedOn) }
    }
    func setPaid(_ id: UUID, day: String?) throws { try commit { try $0.setPaid(id, day: day) } }
    func deleteInvoice(_ id: UUID) throws { try commit { try $0.deleteInvoice(id) } }
    func saveSubmission(_ submission: HealthSubmission, basedOn: HealthSubmission? = nil) throws {
        try commit { try $0.saveSubmission(submission, basedOn: basedOn) }
    }
    func deleteSubmission(_ id: UUID, basedOn: HealthSubmission? = nil) throws { try commit { try $0.deleteSubmission(id, basedOn: basedOn) } }
    func saveDecision(_ decision: HealthDecision, basedOn: HealthDecision? = nil) throws {
        try commit { try $0.saveDecision(decision, basedOn: basedOn) }
    }
    func deleteDecision(_ id: UUID, basedOn: HealthDecision? = nil) throws { try commit { try $0.deleteDecision(id, basedOn: basedOn) } }
    func setBonus(year: Int, amount: Decimal?) throws { try commit { try $0.setBonus(year: year, amount: amount) } }
}
