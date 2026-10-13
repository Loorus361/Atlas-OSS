import SwiftUI

/// Eine Rechnung (#82): Summen (zurück, ausstehend, Eigenanteil), Stand je Kostenträger mit dem nächsten Schritt,
/// „alles erstattet“ als Abkürzung, Positionen mit geteiltem Balken (links Beihilfe, rechts Barmenia, darunter
/// Ergänzung), Bezahlt, Zurückhalten und „schadet der Rückerstattung nicht“.
struct DHealthInvoiceView: View {
    let invoiceID: UUID
    @Environment(HealthModel.self) private var health
    @Environment(DNavigation.self) private var nav
    @Environment(\.dismiss) private var dismiss
    @State private var deleting = false
    @State private var error: String?

    var body: some View {
        if let status = health.status(invoiceID) {
            content(status)
        } else {
            ContentUnavailableView("Rechnung nicht vorhanden", systemImage: "questionmark.circle")
                .background(Paper.background)
        }
    }

    private func content(_ status: HealthInvoiceStatus) -> some View {
        let invoice = status.invoice
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text([HealthText.day(invoice.invoiceDay), invoice.number.map { "Nr. \($0)" }].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote.weight(.semibold)).foregroundStyle(Paper.secondary)
                    Text(invoice.practice).font(.title.weight(.bold)).foregroundStyle(Paper.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                DTileGrid(count: 3) {
                    DStatusTile(label: "Zurück", value: HealthText.money(status.total.reimbursed), action: nil)
                    DStatusTile(label: "Ausstehend", value: HealthText.money(status.total.outstanding), action: nil)
                    DStatusTile(label: "Eigenanteil", value: HealthText.money(status.ownShare),
                                detail: "von \(HealthText.money(invoice.total))", action: nil)
                }
                payers(status)
                positions(status)
                settings(invoice)
                history(invoice)
                PaperDestructiveButton(title: "Rechnung löschen") { deleting = true }
            }
            .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 24)
        }
        .background(Paper.background)
        .tint(Paper.ink)
        .navigationTitle(invoice.practice)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Bearbeiten") { nav.present(.healthInvoice(invoice, scan: false)) }
            }
        }
        .confirmationDialog("Rechnung löschen?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                run { try health.deleteInvoice(invoice.id) }
                if health.invoice(invoiceID) == nil { dismiss() }
            }
        } message: { Text("Nur möglich, solange sie in keiner Einreichung und keinem Bescheid steht.") }
        .privateAlert($error)
    }

    // MARK: Kostenträger

    private func payers(_ status: HealthInvoiceStatus) -> some View {
        let invoice = status.invoice
        let showsSupplement = status.amounts[.supplement] != HealthAmounts()
        let list: [HealthPayer] = showsSupplement ? HealthPayer.allCases : [.beihilfe, .insurer]
        return PaperGroup {
            ForEach(Array(list.enumerated()), id: \.element) { index, payer in
                if index > 0 { PaperDivider().padding(.leading, 60) }
                payerRow(payer, status: status, invoice: invoice)
            }
        }
    }

    @ViewBuilder private func payerRow(_ payer: HealthPayer, status: HealthInvoiceStatus, invoice: HealthInvoice) -> some View {
        let claims = status.claims(payer)
        let amounts = status.amounts[payer] ?? HealthAmounts()
        let waiting = claims.contains { if case .submitted = $0 { true } else { false } }
        let submittable = claims.contains(.notSubmitted) || claims.contains(.held) || claims.contains(.due)
            || DHealthClaims.resubmittable(status, payer: payer)
        VStack(alignment: .leading, spacing: 0) {
            PaperRow(control: submittable
                        ? .plus(.gesundheit, label: "Bei \(HealthText.payer(payer)) (erneut) einreichen") {
                            nav.present(.healthSubmission(payer: payer, invoiceIDs: [invoice.id]))
                        }
                        : waiting ? .plus(.gesundheit, label: "Bescheid \(HealthText.payer(payer)) erfassen") {
                            nav.present(.healthDecision(payer: payer, invoiceIDs: [invoice.id], editing: nil))
                        }
                        : .doneMark,
                     title: HealthText.payer(payer),
                     subtitle: DHealthPayerSummary.detail(amounts),
                     trailing: amounts.reimbursed == 0 ? nil : HealthText.money(amounts.reimbursed))
            if waiting {
                Button { nav.present(.healthDecision(payer: payer, invoiceIDs: [invoice.id], editing: nil)) } label: {
                    Text("\(HealthText.payer(payer)): alles erstattet …").font(.subheadline.weight(.semibold))
                        .foregroundStyle(PaperArea.gesundheit.dark)
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .background(PaperArea.gesundheit.light, in: .capsule)
                }
                .buttonStyle(.plain)
                .padding(.leading, 62).padding(.bottom, 10)
                .accessibilityHint("Öffnet den Bescheid mit allen Positionen wie erwartet; nur Ausnahmen ändern.")
            }
        }
    }

    // MARK: Positionen

    private func positions(_ status: HealthInvoiceStatus) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Positionen").font(.headline)
                Spacer()
                DHealthLegend()
            }
            PaperGroup {
                ForEach(Array(status.positions.enumerated()), id: \.element.position.id) { index, line in
                    if index > 0 { PaperDivider().padding(.leading, 16) }
                    DHealthPositionLine(status: line)
                }
            }
        }
    }

    // MARK: Einstellungen

    private func settings(_ invoice: HealthInvoice) -> some View {
        PaperGroup {
            Toggle(isOn: Binding(get: { invoice.paidDay != nil }, set: { paid in
                run { try health.setPaid(invoice.id, day: paid ? HealthDay.string(.now) : nil) }
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bezahlt")
                    Text(invoice.paidDay.map { "am \(HealthText.day($0))" } ?? invoice.dueDay.map { "zahlbar bis \(HealthText.day($0))" } ?? "noch nicht")
                        .font(.footnote).foregroundStyle(Paper.secondary)
                }
            }
            .tint(Paper.running).padding(.horizontal, 16).frame(minHeight: 60)
            PaperDivider().padding(.leading, 16)
            toggle("Bei Barmenia zurückhalten", detail: "Für die Beitragsrückerstattung", value: invoice.insurerHeld) { value in
                var copy = invoice; copy.insurerHeld = value; return copy
            }
            PaperDivider().padding(.leading, 16)
            toggle("Schadet der Rückerstattung nicht", detail: "Vorsorge, Schutzimpfung, Zahnprophylaxe", value: invoice.bonusNeutral) { value in
                var copy = invoice; copy.bonusNeutral = value; return copy
            }
            if let note = invoice.note {
                PaperDivider().padding(.leading, 16)
                Text(note).font(.footnote).foregroundStyle(Paper.secondary)
                    .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
    }

    private func toggle(_ title: String, detail: String, value: Bool, change: @escaping (Bool) -> HealthInvoice) -> some View {
        Toggle(isOn: Binding(get: { value }, set: { new in
            guard let current = health.invoice(invoiceID) else { return }
            run { try health.saveInvoice(change(new), basedOn: current) }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.footnote).foregroundStyle(Paper.secondary)
            }
        }
        .tint(Paper.running).padding(.horizontal, 16).frame(minHeight: 60)
    }

    // MARK: Vorgänge

    @ViewBuilder private func history(_ invoice: HealthInvoice) -> some View {
        let subs = health.submissions(for: invoice.id)
        let decs = health.decisions(for: invoice.id)
        if !subs.isEmpty || !decs.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Einreichungen und Bescheide").font(.headline)
                PaperGroup {
                    ForEach(decs) { decision in
                        PaperLinkRow(title: "Bescheid \(HealthText.payer(decision.payer))", value: HealthText.day(decision.day)) {
                            nav.present(.healthDecision(payer: decision.payer, invoiceIDs: [], editing: decision))
                        }
                        PaperDivider().padding(.leading, 16)
                    }
                    ForEach(subs) { submission in
                        PaperLinkRow(title: "Eingereicht \(HealthText.payer(submission.payer))", value: HealthText.day(submission.day)) {
                            nav.present(.healthSubmission(payer: submission.payer, invoiceIDs: [], editing: submission))
                        }
                        PaperDivider().padding(.leading, 16)
                    }
                }
            }
        }
    }

    private func run(_ action: () throws -> Void) {
        do { try withAnimation { try action() } } catch { self.error = error.localizedDescription }
    }
}

/// Position mit geteiltem Balken: links Beihilfe, rechts Barmenia; darunter ein Streifen für die Ergänzung.
struct DHealthPositionLine: View {
    let status: HealthPositionStatus

    var body: some View {
        let p = status.position
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let code = p.code { Text(code).font(.footnote.weight(.semibold)).foregroundStyle(Paper.secondary).monospacedDigit() }
                Text(p.text).foregroundStyle(Paper.ink).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(HealthText.money(p.amount)).monospacedDigit()
            }
            if let factor = p.factor {
                Text("Faktor \(HealthText.factorInput(factor))\(factor > Decimal(string: "3.5")! ? " · über 3,5-fach: Beihilfe kürzt voraussichtlich" : "")")
                    .font(.footnote).foregroundStyle(factor > Decimal(string: "3.5")! ? Paper.overdue : Paper.secondary)
            }
            HStack(spacing: 3) {
                half(.beihilfe)
                half(.insurer)
            }
            if status.expected[.supplement, default: 0] > 0 || status.claims[.supplement]?.isSettled == true {
                HStack(spacing: 3) {
                    claimBar(.supplement).frame(height: 5)
                    Color.clear
                }
                .frame(height: 5)
            }
            Text(detail).font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private func half(_ payer: HealthPayer) -> some View { claimBar(payer).frame(height: 10) }

    private func claimBar(_ payer: HealthPayer) -> some View {
        let claim = status.claims[payer] ?? .notNeeded
        let expected = status.expected[payer] ?? 0
        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Paper.track)
                switch claim {
                case .settled(let value, _, _):
                    let share = expected <= 0 ? 1 : min(1, max(0, NSDecimalNumber(decimal: value / expected).doubleValue))
                    Capsule().fill(DHealthBar.reimbursed).frame(width: proxy.size.width * share)
                    if share < 1 {
                        Capsule().fill(Paper.overdue.opacity(0.35))
                            .frame(width: proxy.size.width * (1 - share)).offset(x: proxy.size.width * share)
                    }
                case .submitted: Capsule().fill(DHealthBar.pending)
                case .due: Capsule().fill(DHealthBar.due)
                case .held: Capsule().strokeBorder(DHealthBar.open, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                case .notSubmitted: Capsule().fill(DHealthBar.open)
                case .notNeeded: EmptyView()
                }
            }
        }
    }

    private var detail: String {
        [HealthPayer.beihilfe, .insurer, .supplement].compactMap { payer -> String? in
            guard let claim = status.claims[payer], claim != .notNeeded else { return nil }
            var text = "\(HealthText.payer(payer)): \(HealthText.claim(claim, expected: status.expected[payer] ?? 0))"
            if case .settled(_, let reason?, _) = claim { text += " (\(reason))" }
            return text
        }.joined(separator: " · ")
    }
}

/// Kleine Legende der Balkenfarben.
struct DHealthLegend: View {
    var body: some View {
        HStack(spacing: 8) {
            item(DHealthBar.reimbursed, "erstattet")
            item(DHealthBar.pending, "eingereicht")
            item(DHealthBar.open, "offen")
        }
        .font(.caption2).foregroundStyle(Paper.secondary)
        .accessibilityHidden(true)
    }
    private func item(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 3) { Circle().fill(color).frame(width: 7, height: 7); Text(text) }
    }
}
