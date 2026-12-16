import Foundation
#if SWIFT_PACKAGE
@testable import AtlasHealthLogic
#endif

/// Gesundheit: Arztrechnungen, Beihilfe, Barmenia, Ergänzung und Beitragsrückerstattung mit den Regeln aus `HealthLedger`.
enum GesundheitAbfragen {
    static func snapshot(environment: [String: String] = ProcessInfo.processInfo.environment) throws -> HealthSnapshot {
        try HealthStore(HealthDatabase.openReadOnly(at: try Speicher.gesundheit.existingURL(environment: environment))).snapshot()
    }

    static func ueberblick(jahr: Int? = nil, environment: [String: String] = ProcessInfo.processInfo.environment) throws -> JSON {
        let snapshot = try snapshot(environment: environment)
        let today = HealthDay.string(.now)
        let ledger = HealthLedger(invoices: snapshot.invoices, submissions: snapshot.submissions, decisions: snapshot.decisions)
        let invoicesByID = Dictionary(snapshot.invoices.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        let allStatuses = ledger.statuses
        let filteredStatuses = jahr.map { year in allStatuses.filter { $0.invoice.serviceYear == year } } ?? allStatuses

        var totalAmounts = HealthAmounts()
        var byPayer: [HealthPayer: HealthAmounts] = [:]
        var ownShareTotal: Decimal = 0
        var invoiceSum: Decimal = 0
        var unpaidCount = 0
        var unpaidSum: Decimal = 0
        for status in filteredStatuses {
            invoiceSum += status.invoice.total
            ownShareTotal += status.ownShare
            totalAmounts = totalAmounts + status.total
            for payer in HealthPayer.allCases {
                if let amount = status.amounts[payer] {
                    byPayer[payer] = (byPayer[payer] ?? HealthAmounts()) + amount
                }
            }
            if !status.isPaid {
                unpaidCount += 1
                unpaidSum += status.invoice.total
            }
        }

        let tasks = ledger.tasks(today: today).filter { task in
            guard let jahr else { return true }
            if case .bonusReview(let year) = task.kind { return year == jahr }
            if let id = task.invoiceID, let invoice = invoicesByID[id] { return invoice.serviceYear == jahr }
            return true
        }

        let years: [Int]
        if let jahr {
            years = [jahr]
        } else {
            let fromInvoices = Set(snapshot.invoices.map(\.serviceYear)).filter { $0 > 0 }
            let fromBonus = Set(snapshot.bonusYears.map(\.year))
            years = Array(fromInvoices.union(fromBonus)).sorted(by: >)
        }
        let bonusByYear = Dictionary(snapshot.bonusYears.map { ($0.year, $0) }, uniquingKeysWith: { a, _ in a })
        let bonusVerdicts = years.map { year -> JSON in
            let verdict = HealthBonusVerdict.evaluate(year: year, ledger: ledger, bonus: bonusByYear[year])
            return [
                "jahr": verdict.year,
                "urteil": bonusKind(verdict.kind),
                "hinweis": HealthText.bonus(verdict),
                "zurueckgehalten_eur": eur(verdict.held),
                "zurueckgehalten_anzahl": verdict.heldCount,
                "zurueckgehalten_gesamt_eur": eur(verdict.allHeld),
                "zurueckgehalten_gesamt_anzahl": verdict.allHeldCount,
                "moegliche_rueckerstattung_eur": orNull(verdict.possible.map(eur)),
            ]
        }

        var result: JSON = [
            "datum": today,
            "jahr": orNull(jahr),
            "rechnungen_anzahl": filteredStatuses.count,
            "rechnungen_summe_eur": eur(invoiceSum),
            "unbezahlt_anzahl": unpaidCount,
            "unbezahlt_summe_eur": eur(unpaidSum),
            "summen": amountsJSON(totalAmounts, ownShare: ownShareTotal),
            "je_kostentraeger": [
                "beihilfe": amountsJSON(byPayer[.beihilfe] ?? HealthAmounts()),
                "barmenia": amountsJSON(byPayer[.insurer] ?? HealthAmounts()),
                "ergaenzung": amountsJSON(byPayer[.supplement] ?? HealthAmounts()),
            ] as JSON,
            "aufgaben": tasks.map { taskJSON($0, invoicesByID: invoicesByID) },
            "beitragsrueckerstattung": bonusVerdicts,
            "stand": orNull(Speicher.gesundheit.stand(environment: environment)),
        ]
        if !snapshot.errors.isEmpty { result["warnung"] = snapshot.errors }
        return result
    }

    static func rechnungen(zeitraum: Zeitraum? = nil, jahr: Int? = nil, statusFilter: String? = nil,
                           praxisFilter: String? = nil, mitPositionen: Bool = false,
                           environment: [String: String] = ProcessInfo.processInfo.environment) throws -> JSON {
        let validStatuses = ["alle", "offen", "in_bearbeitung", "zurueckgehalten", "erledigt", "unbezahlt"]
        let normalizedStatus = statusFilter?.lowercased() ?? "alle"
        guard validStatuses.contains(normalizedStatus) else {
            throw ToolError("„status“ muss einer dieser Werte sein: \(validStatuses.joined(separator: ", ")).")
        }

        let snapshot = try snapshot(environment: environment)
        let ledger = HealthLedger(invoices: snapshot.invoices, submissions: snapshot.submissions, decisions: snapshot.decisions)
        let foldedPractice = praxisFilter.map(fold)

        let statuses = ledger.statuses.filter { status in
            let invoice = status.invoice
            if let zeitraum, !zeitraum.contains(invoice.invoiceDay) { return false }
            if let jahr, invoice.serviceYear != jahr { return false }
            if let foldedPractice, !fold(invoice.practice).contains(foldedPractice) { return false }
            switch normalizedStatus {
            case "alle": return true
            case "offen": return status.phase == .open
            case "in_bearbeitung": return status.phase == .inProgress
            case "zurueckgehalten": return status.phase == .held
            case "erledigt": return status.phase == .done
            case "unbezahlt": return !status.isPaid
            default: return true
            }
        }.sorted { ($0.invoice.invoiceDay, $0.invoice.id.uuidString) > ($1.invoice.invoiceDay, $1.invoice.id.uuidString) }

        var result: JSON = [
            "zeitraum": orNull(zeitraum?.json),
            "jahr": orNull(jahr),
            "status_filter": normalizedStatus,
            "anzahl": statuses.count,
            "summe_eur": eur(statuses.reduce(Decimal(0)) { $0 + $1.invoice.total }),
            "ausstehend_eur": eur(statuses.reduce(Decimal(0)) { $0 + $1.total.outstanding }),
            "rechnungen": statuses.map { invoiceJSON($0, includePositions: mitPositionen) },
            "stand": orNull(Speicher.gesundheit.stand(environment: environment)),
        ]
        if !snapshot.errors.isEmpty { result["warnung"] = snapshot.errors }
        return result
    }

    static func taskJSON(_ task: HealthTask, invoicesByID: [UUID: HealthInvoice]) -> JSON {
        let invoice = task.invoiceID.flatMap { invoicesByID[$0] }
        var json: JSON = [
            "id": task.id,
            "beschreibung": HealthText.task(task),
            "faellig_am": task.day,
            "ueberfaellig": task.overdue,
            "rechnung_id": orNull(task.invoiceID?.uuidString),
            "praxis": orNull(invoice?.practice),
        ]
        switch task.kind {
        case .pay(let due):
            json["art"] = "bezahlen"
            json["zahlbar_bis"] = due
            json["betrag_eur"] = orNull(invoice.map { eur($0.total) })
        case .supplement(let amount):
            json["art"] = "ergaenzung_nachreichen"
            json["betrag_eur"] = eur(amount)
        case .deadline(let payer, let day):
            json["art"] = "frist"
            json["kostentraeger"] = HealthText.payer(payer)
            json["frist_am"] = day
        case .awaitingDecision(let payer, let since):
            json["art"] = "bescheid_offen"
            json["kostentraeger"] = HealthText.payer(payer)
            json["eingereicht_am"] = since
        case .bonusReview(let year):
            json["art"] = "beitragsrueckerstattung_pruefen"
            json["jahr"] = year
        }
        return json
    }

    private static func invoiceJSON(_ status: HealthInvoiceStatus, includePositions: Bool) -> JSON {
        let invoice = status.invoice
        var json: JSON = [
            "id": invoice.id.uuidString,
            "praxis": invoice.practice,
            "rechnungsdatum": invoice.invoiceDay,
            "behandlungsdatum": orNull(invoice.treatmentDay),
            "leistungsjahr": invoice.serviceYear,
            "rechnungsnummer": orNull(invoice.number),
            "zahlbar_bis": orNull(invoice.dueDay),
            "bezahlt_am": orNull(invoice.paidDay),
            "bezahlt": status.isPaid,
            "betrag_eur": eur(invoice.total),
            "betrag": HealthText.money(invoice.total),
            "status": phaseKey(status.phase),
            "status_text": HealthText.phase(status.phase),
            "beihilfe_prozent": invoice.beihilfePercent,
            "bei_barmenia_zurueckgehalten": invoice.insurerHeld,
            "bonus_neutral": invoice.bonusNeutral,
            "erstattet_eur": eur(status.total.reimbursed),
            "ausstehend_eur": eur(status.total.outstanding),
            "eigenanteil_eur": eur(status.ownShare),
            "kostentraeger": [
                "beihilfe": HealthText.amounts(status.amounts[.beihilfe] ?? HealthAmounts()),
                "barmenia": HealthText.amounts(status.amounts[.insurer] ?? HealthAmounts()),
                "ergaenzung": HealthText.amounts(status.amounts[.supplement] ?? HealthAmounts()),
            ] as JSON,
            "positionen_anzahl": invoice.positions.count,
            "notiz": orNull(invoice.note),
        ]
        if includePositions {
            json["positionen"] = status.positions.map { pos -> JSON in [
                "id": pos.position.id.uuidString,
                "ziffer": orNull(pos.position.code),
                "leistung": pos.position.text,
                "faktor": orNull(pos.position.factor.map { NSDecimalNumber(decimal: $0).doubleValue }),
                "betrag_eur": eur(pos.position.amount),
                "behandlungstag": orNull(pos.position.day),
                "beihilfe": claimJSON(pos.claims[.beihilfe] ?? .notSubmitted, expected: pos.expected[.beihilfe] ?? 0),
                "barmenia": claimJSON(pos.claims[.insurer] ?? .notSubmitted, expected: pos.expected[.insurer] ?? 0),
                "ergaenzung": claimJSON(pos.claims[.supplement] ?? .notNeeded, expected: pos.expected[.supplement] ?? 0),
            ] }
        }
        return json
    }

    private static func claimJSON(_ claim: HealthClaim, expected: Decimal) -> JSON {
        var json: JSON = [
            "erwartet_eur": eur(expected),
            "text": HealthText.claim(claim, expected: expected),
        ]
        switch claim {
        case .notSubmitted: json["status"] = "nicht_eingereicht"
        case .held: json["status"] = "zurueckgehalten"
        case .notNeeded: json["status"] = "nicht_noetig"
        case .due: json["status"] = "nachreichen"
        case .submitted(let day):
            json["status"] = "eingereicht"
            json["datum"] = day
        case .settled(let reimbursed, let reason, let day):
            json["status"] = "beschieden"
            json["erstattet_eur"] = eur(reimbursed)
            json["datum"] = day
            json["begruendung"] = orNull(reason)
        }
        return json
    }

    private static func amountsJSON(_ amounts: HealthAmounts, ownShare: Decimal? = nil) -> JSON {
        var json: JSON = [
            "erstattet_eur": eur(amounts.reimbursed),
            "eingereicht_eur": eur(amounts.pending),
            "nicht_eingereicht_eur": eur(amounts.notSubmitted),
            "zurueckgehalten_eur": eur(amounts.held),
            "nachzureichen_eur": eur(amounts.due),
            "abgelehnt_eur": eur(amounts.shortfall),
            "ausstehend_eur": eur(amounts.outstanding),
        ]
        if let ownShare { json["eigenanteil_eur"] = eur(ownShare) }
        return json
    }

    private static func phaseKey(_ phase: HealthPhase) -> String {
        switch phase {
        case .open: "offen"
        case .inProgress: "in_bearbeitung"
        case .held: "zurueckgehalten"
        case .done: "erledigt"
        }
    }

    private static func bonusKind(_ kind: HealthBonusVerdict.Kind) -> String {
        switch kind {
        case .nothingHeld: "nichts_zurueckgehalten"
        case .onlyNeutralHeld: "nur_unschaedliche_zurueckgehalten"
        case .alreadyLost: "rueckerstattung_bereits_verfallen"
        case .amountMissing: "betrag_fehlt"
        case .submitPays: "einreichen_lohnt_sich"
        case .holdPays: "zurueckhalten_lohnt_sich"
        }
    }

    static func eur(_ value: Decimal) -> Double {
        var copy = value, rounded = Decimal()
        NSDecimalRound(&rounded, &copy, 2, .plain)
        return NSDecimalNumber(decimal: rounded).doubleValue
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
    }
}
