import Foundation

/// Stand einer Position bei einem Kostenträger. Wird aus Einreichungen und Bescheiden abgeleitet, nie gespeichert;
/// so sind Teilerstattungen und erneute Einreichungen ohne Schalter abgedeckt (docs/GESUNDHEIT.md).
enum HealthClaim: Equatable, Sendable {
    /// Noch nicht eingereicht.
    case notSubmitted
    /// Bewusst nicht bei der Versicherung eingereicht (Beitragsrückerstattung).
    case held
    /// Ergänzung: nichts nachzureichen (oder die Beihilfe hat noch nicht entschieden).
    case notNeeded
    /// Ergänzung: Fehlbetrag der Beihilfe nachreichen.
    case due
    case submitted(day: String)
    case settled(reimbursed: Decimal, reason: String?, day: String)

    var isSettled: Bool { if case .settled = self { true } else { false } }
}

struct HealthPositionStatus: Equatable, Sendable {
    let position: HealthPosition
    /// Erwarteter Anteil je Kostenträger; bei der Ergänzung der weitergegebene Fehlbetrag der Beihilfe.
    let expected: [HealthPayer: Decimal]
    let claims: [HealthPayer: HealthClaim]

    func reimbursed(_ payer: HealthPayer) -> Decimal {
        if case .settled(let value, _, _) = claims[payer] { value } else { 0 }
    }
    var reimbursedTotal: Decimal { HealthPayer.allCases.reduce(0) { $0 + reimbursed($1) } }
}

/// Beträge einer Rechnung (oder Summe mehrerer) nach Stand, je Kostenträger und gesamt.
struct HealthAmounts: Equatable, Sendable {
    var reimbursed: Decimal = 0
    /// Eingereicht, Bescheid steht aus.
    var pending: Decimal = 0
    var notSubmitted: Decimal = 0
    var held: Decimal = 0
    /// Ergänzung nachzureichen.
    var due: Decimal = 0
    /// Laut Bescheid nicht erstattet (und nicht weitergegeben).
    var shortfall: Decimal = 0

    /// Noch nicht zurück, aber erwartet oder möglich.
    var outstanding: Decimal { pending + notSubmitted + held + due }

    static func + (a: Self, b: Self) -> Self {
        Self(reimbursed: a.reimbursed + b.reimbursed, pending: a.pending + b.pending, notSubmitted: a.notSubmitted + b.notSubmitted,
             held: a.held + b.held, due: a.due + b.due, shortfall: a.shortfall + b.shortfall)
    }
}

enum HealthPhase: Int, Comparable, Sendable {
    /// Etwas ist zu tun (nicht eingereicht oder Ergänzung nachzureichen).
    case open
    /// Eingereicht, Bescheide stehen aus.
    case inProgress
    /// Nur noch zurückgehalten (Beitragsrückerstattung).
    case held
    case done
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

struct HealthInvoiceStatus: Identifiable, Equatable, Sendable {
    let invoice: HealthInvoice
    let positions: [HealthPositionStatus]
    let amounts: [HealthPayer: HealthAmounts]
    var id: UUID { invoice.id }

    var total: HealthAmounts { amounts.values.reduce(HealthAmounts(), +) }
    /// Eigenanteil: Rechnungsbetrag abzüglich Erstattungen und allem, was noch zurückkommen kann.
    var ownShare: Decimal { invoice.total - total.reimbursed - total.outstanding }
    var phase: HealthPhase {
        let sum = total
        if sum.notSubmitted != 0 || sum.due != 0 { return .open }
        if sum.pending != 0 { return .inProgress }
        if sum.held != 0 { return .held }
        return .done
    }
    /// Zusammenfassender Stand eines Kostenträgers über alle Positionen.
    func claims(_ payer: HealthPayer) -> [HealthClaim] { positions.compactMap { $0.claims[payer] } }
    var isPaid: Bool { invoice.paidDay != nil }
}

/// Aufgaben für Heute und Erinnerungen. Nur Fälliges, nichts Vorsorgliches (Issue #82).
struct HealthTask: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case pay(dueDay: String)
        case supplement(amount: Decimal)
        /// Antragsfrist läuft ab (Beihilfe bzw. Verjährung bei der Versicherung).
        case deadline(HealthPayer, day: String)
        /// Bescheid seit mehr als `HealthRules.decisionWaitDays` offen.
        case awaitingDecision(HealthPayer, since: String)
        /// Nach Jahresende: zurückgehaltene Rechnungen des Jahres prüfen.
        case bonusReview(year: Int)
    }
    let invoiceID: UUID?
    let kind: Kind
    /// Ab diesem Tag fällig bzw. überfällig; sortiert die Liste.
    let day: String
    let overdue: Bool

    var id: String {
        switch kind {
        case .pay: "pay-\(invoiceID?.uuidString ?? "")"
        case .supplement: "supplement-\(invoiceID?.uuidString ?? "")"
        case .deadline(let payer, _): "deadline-\(payer.rawValue)-\(invoiceID?.uuidString ?? "")"
        case .awaitingDecision(let payer, let since): "await-\(payer.rawValue)-\(since)-\(invoiceID?.uuidString ?? "")"
        case .bonusReview(let year): "bonus-\(year)"
        }
    }
}

/// Feste Regeln (Quellen in docs/GESUNDHEIT.md). Keine Einstellungen, damit Fristen nicht versehentlich verstellt werden.
enum HealthRules {
    /// § 54 LBhVO Berlin (seit 01.03.2026): drei Jahre ab Rechnungsdatum.
    static let beihilfeYears = 3
    /// Annahme: keine tarifliche Frist bekannt, daher gesetzliche Verjährung (3 Jahre ab Ende des Rechnungsjahres).
    static let insurerYears = 3
    /// Warnung vor Fristablauf.
    static let deadlineLeadDays = 90
    /// Zahlungsfrist erscheint so viele Tage vorher in Heute.
    static let paymentLeadDays = 7
    /// Bescheid gilt danach als lange offen (sechs Wochen).
    static let decisionWaitDays = 42

    static func deadline(_ payer: HealthPayer, invoiceDay: String) throws -> String {
        switch payer {
        case .beihilfe: return try HealthDay.adding(years: beihilfeYears, to: invoiceDay)
        case .insurer, .supplement:
            let year = (Int(invoiceDay.prefix(4)) ?? 0) + insurerYears
            return String(format: "%04d-12-31", year)
        }
    }

    /// Anteil der Beihilfe an einem Betrag, auf Cent gerundet; die Versicherung erhält den Rest, damit die Summe stimmt.
    static func beihilfeShare(_ amount: Decimal, percent: Int) -> Decimal {
        var value = amount * Decimal(percent) / 100, rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        return rounded
    }
}

/// Ableitung aller Stände aus dem gespeicherten Bestand.
struct HealthLedger: Sendable {
    let invoices: [HealthInvoice]
    let submissions: [HealthSubmission]
    let decisions: [HealthDecision]

    func status(_ invoice: HealthInvoice) -> HealthInvoiceStatus {
        let subs = submissions.filter { $0.invoiceIDs.contains(invoice.id) }
        let decs = decisions.filter { $0.results.contains { $0.invoiceID == invoice.id } }
        var amounts: [HealthPayer: HealthAmounts] = [:]
        let positions = invoice.positions.map { position in
            let beihilfe = HealthRules.beihilfeShare(position.amount, percent: invoice.beihilfePercent)
            var expected: [HealthPayer: Decimal] = [.beihilfe: beihilfe, .insurer: position.amount - beihilfe]
            var claims: [HealthPayer: HealthClaim] = [:]
            for payer in [HealthPayer.beihilfe, .insurer] {
                claims[payer] = Self.claim(payer, position: position.id, subs: subs, decs: decs)
                    ?? (payer == .insurer && invoice.insurerHeld ? .held : .notSubmitted)
            }
            // Ergänzung: nur der weitergegebene Fehlbetrag der Beihilfe.
            var shortfall: Decimal = 0
            if case .settled(let value, _, let day)? = claims[.beihilfe],
               let decision = Self.latestDecision(.beihilfe, position: position.id, decs: decs), decision.day == day,
               decision.forwardsShortfall, value < beihilfe {
                shortfall = beihilfe - value
            }
            expected[.supplement] = shortfall
            claims[.supplement] = Self.claim(.supplement, position: position.id, subs: subs, decs: decs)
                ?? (shortfall > 0 ? .due : .notNeeded)
            for payer in HealthPayer.allCases {
                amounts[payer, default: HealthAmounts()] = amounts[payer, default: HealthAmounts()]
                    + Self.amounts(claims[payer]!, expected: expected[payer]!, forwarded: payer == .beihilfe ? shortfall : 0)
            }
            return HealthPositionStatus(position: position, expected: expected, claims: claims)
        }
        return HealthInvoiceStatus(invoice: invoice, positions: positions, amounts: amounts)
    }

    var statuses: [HealthInvoiceStatus] { invoices.map(status) }

    private static func latestDecision(_ payer: HealthPayer, position: UUID, decs: [HealthDecision]) -> HealthDecision? {
        decs.filter { $0.payer == payer && $0.results.contains { $0.positionID == position } }
            .max { ($0.day, $0.id.uuidString) < ($1.day, $1.id.uuidString) }
    }

    /// Letzter Bescheid gilt, außer die Rechnung wurde danach erneut eingereicht (späterer Tag).
    private static func claim(_ payer: HealthPayer, position: UUID, subs: [HealthSubmission], decs: [HealthDecision]) -> HealthClaim? {
        let lastSub = subs.filter { $0.payer == payer }.max { ($0.day, $0.id.uuidString) < ($1.day, $1.id.uuidString) }
        if let decision = latestDecision(payer, position: position, decs: decs),
           let result = decision.results.first(where: { $0.positionID == position }) {
            if let lastSub, lastSub.day > decision.day { return .submitted(day: lastSub.day) }
            return .settled(reimbursed: result.reimbursed, reason: result.reason, day: decision.day)
        }
        return lastSub.map { .submitted(day: $0.day) }
    }

    private static func amounts(_ claim: HealthClaim, expected: Decimal, forwarded: Decimal) -> HealthAmounts {
        var a = HealthAmounts()
        switch claim {
        case .notSubmitted: a.notSubmitted = expected
        case .held: a.held = expected
        case .notNeeded: break
        case .due: a.due = expected
        case .submitted: a.pending = expected
        case .settled(let value, _, _):
            a.reimbursed = value
            // Was an die Ergänzung weitergeht, ist kein endgültiger Fehlbetrag der Beihilfe.
            a.shortfall = max(0, expected - value - forwarded)
        }
        return a
    }

    // MARK: Aufgaben

    func tasks(today: String) -> [HealthTask] {
        var result: [HealthTask] = []
        for status in statuses {
            let invoice = status.invoice
            if invoice.paidDay == nil, let due = invoice.dueDay,
               let lead = try? HealthDay.adding(days: -HealthRules.paymentLeadDays, to: due), lead <= today {
                result.append(HealthTask(invoiceID: invoice.id, kind: .pay(dueDay: due), day: due, overdue: due < today))
            }
            let total = status.total
            if total.due > 0 {
                result.append(HealthTask(invoiceID: invoice.id, kind: .supplement(amount: total.due), day: today, overdue: false))
            }
            for payer in [HealthPayer.beihilfe, .insurer] where (status.amounts[payer]?.notSubmitted ?? 0) != 0
                || (payer == .insurer && (status.amounts[payer]?.held ?? 0) != 0) {
                guard let deadline = try? HealthRules.deadline(payer, invoiceDay: invoice.invoiceDay),
                      let warn = try? HealthDay.adding(days: -HealthRules.deadlineLeadDays, to: deadline), warn <= today else { continue }
                result.append(HealthTask(invoiceID: invoice.id, kind: .deadline(payer, day: deadline), day: deadline,
                                         overdue: deadline < today))
            }
            for payer in HealthPayer.allCases {
                let waiting = status.claims(payer).compactMap { claim -> String? in
                    if case .submitted(let day) = claim { day } else { nil }
                }
                guard let since = waiting.min(), let limit = try? HealthDay.adding(days: HealthRules.decisionWaitDays, to: since),
                      limit <= today else { continue }
                result.append(HealthTask(invoiceID: invoice.id, kind: .awaitingDecision(payer, since: since), day: limit, overdue: false))
            }
        }
        let currentYear = Int(today.prefix(4)) ?? 0
        let heldYears = Set(statuses.filter { ($0.amounts[.insurer]?.held ?? 0) != 0 }.map(\.invoice.serviceYear))
        for year in heldYears.sorted() where year < currentYear {
            result.append(HealthTask(invoiceID: nil, kind: .bonusReview(year: year), day: String(format: "%04d-01-01", year + 1),
                                     overdue: false))
        }
        return result.sorted { ($0.overdue ? 0 : 1, $0.day, $0.id) < ($1.overdue ? 0 : 1, $1.day, $1.id) }
    }
}

/// Beitragsrückerstattung eines Jahres: lohnt es sich, zurückgehaltene Rechnungen einzureichen?
struct HealthBonusVerdict: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// Nichts zurückgehalten.
        case nothingHeld
        /// Eine Rechnung des Jahres (nicht unschädlich) wurde schon bei der Versicherung eingereicht.
        case alreadyLost
        /// Möglicher Betrag fehlt noch.
        case amountMissing
        case submitPays
        case holdPays
    }
    let year: Int
    let held: Decimal
    let heldCount: Int
    let possible: Decimal?
    let kind: Kind

    static func evaluate(year: Int, ledger: HealthLedger, bonus: HealthBonusYear?) -> HealthBonusVerdict {
        let statuses = ledger.statuses.filter { $0.invoice.serviceYear == year }
        let heldStatuses = statuses.filter { ($0.amounts[.insurer]?.held ?? 0) != 0 }
        let held = heldStatuses.reduce(Decimal(0)) { $0 + ($1.amounts[.insurer]?.held ?? 0) }
        // Ergänzung zählt als eigener Tarif nicht mit (Annahme, docs/GESUNDHEIT.md).
        let lost = statuses.contains { status in
            !status.invoice.bonusNeutral && status.claims(.insurer).contains { claim in
                switch claim { case .submitted, .settled: true; default: false }
            }
        }
        let kind: Kind = if heldStatuses.isEmpty { .nothingHeld }
            else if lost { .alreadyLost }
            else if let bonus { held > bonus.amount ? .submitPays : .holdPays }
            else { .amountMissing }
        return HealthBonusVerdict(year: year, held: held, heldCount: heldStatuses.count, possible: bonus?.amount, kind: kind)
    }
}
