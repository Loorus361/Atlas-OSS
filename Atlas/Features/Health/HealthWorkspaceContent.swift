import SwiftUI

// Bereich Gesundheit am Mac (docs/GESUNDHEIT.md): Erstattungen (offene Beträge, Fälliges, Beitragsrückerstattung),
// Rechnungen, Einreichungen und Bescheide erfassen und bearbeiten, GOÄ-Ziffern nachschlagen.

struct HealthWorkspaceContent: View {
    let page: HealthPage
    var body: some View {
        Group {
            switch page {
            case .overview: PageScroll { HealthOverviewPage() }
            case .invoices: PageScroll { HealthInvoicesPage() }
            case .goae: PageScroll { GoaeSearchPage() }
            }
        }
        .id(page)
    }
}

private struct HealthLoadError: View {
    let text: String
    var body: some View {
        Label("Gesundheitsdaten nicht vollständig lesbar: \(text)", systemImage: "exclamationmark.triangle.fill")
            .font(.callout).foregroundStyle(Palette.orange).fixedSize(horizontal: false, vertical: true)
    }
}

/// Erstattungen: je Kostenträger erstattet und offen, Fälliges, Beitragsrückerstattung.
private struct HealthOverviewPage: View {
    @Environment(HealthModel.self) private var health

    var body: some View {
        Surface(padding: 24) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Erstattungen", systemImage: "chart.bar.xaxis").font(.title2.weight(.semibold))
                    Spacer()
                    Text("Noch nicht zurück: \(HealthText.money(health.outstanding))\(health.loadError == nil ? "" : " (unvollständig)")").font(.title3).monospacedDigit()
                }
                if let error = health.loadError { HealthLoadError(text: error) }
                if health.invoices.isEmpty && health.loadError == nil {
                    Text("Noch keine Rechnungen. Erfassen unter „Rechnungen“ oder am iPhone.").foregroundStyle(Palette.muted)
                }
                ForEach(HealthPayer.allCases, id: \.self) { payer in
                    let amounts = health.amounts(payer)
                    if payer != .supplement || amounts != HealthAmounts() { MacPayerRow(payer: payer, amounts: amounts) }
                }
            }
        }
        if !health.tasks.isEmpty {
            Surface(padding: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Zu erledigen").font(.title3.weight(.semibold))
                    ForEach(health.tasks) { task in
                        HStack {
                            Image(systemName: task.overdue ? "exclamationmark.circle.fill" : "circle")
                                .foregroundStyle(task.overdue ? Palette.orange : Palette.muted)
                            Text(task.invoiceID.flatMap(health.invoice)?.practice ?? "Beitragsrückerstattung")
                            Text(HealthText.task(task)).foregroundStyle(Palette.muted)
                            Spacer()
                        }
                    }
                }
            }
        }
        Surface(padding: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Beitragsrückerstattung").font(.title3.weight(.semibold))
                let year = Int(health.today.prefix(4)) ?? 2026
                ForEach([year, year - 1], id: \.self) { y in
                    let verdict = health.bonusVerdict(year: y)
                    HStack(alignment: .firstTextBaseline) {
                        Text(String(y)).monospacedDigit().frame(width: 50, alignment: .leading)
                        Text(HealthText.bonus(verdict)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

private struct MacPayerRow: View {
    let payer: HealthPayer
    let amounts: HealthAmounts
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(HealthText.payer(payer)).font(.headline)
                Spacer()
                Text("\(HealthText.money(amounts.reimbursed)) erstattet").monospacedDigit()
            }
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 2) {
                GridRow {
                    value("eingereicht", amounts.pending)
                    value("nachzureichen", amounts.due)
                    value("nicht eingereicht", amounts.notSubmitted)
                    value("zurückgehalten", amounts.held)
                    value("abgelehnt", amounts.shortfall)
                }
            }
        }
        .padding(.vertical, 4)
    }
    private func value(_ label: String, _ amount: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.caption).foregroundStyle(Palette.muted)
            Text(HealthText.money(amount)).monospacedDigit().foregroundStyle(amount == 0 ? Palette.muted : .primary)
        }
    }
}

/// Rechnungen nach Stand; aufklappbar mit Positionen und Stand je Kostenträger.
private struct HealthInvoicesPage: View {
    @Environment(HealthModel.self) private var health
    @State private var creating = false
    @State private var claimSheet: HealthClaimSheet?

    var body: some View {
        let byPhase = Dictionary(grouping: health.statuses, by: \.phase)
        Surface(padding: 24) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Rechnungen", systemImage: "doc.text").font(.title2.weight(.semibold))
                    Spacer()
                    Button("Rechnung erfassen", systemImage: "plus") { creating = true }
                        .buttonStyle(AtlasButtonStyle()).disabled(health.store == nil)
                }
                if !health.invoices.isEmpty {
                    HStack(spacing: 8) {
                        Button("Einreichen", systemImage: "paperplane") {
                            claimSheet = .submission(payer: nil, invoiceIDs: [], editing: nil)
                        }
                        Button("Bescheid erfassen", systemImage: "envelope.open") {
                            claimSheet = .decision(payer: nil, invoiceIDs: [], editing: nil)
                        }
                    }
                    .disabled(health.store == nil)
                }
                if let error = health.loadError { HealthLoadError(text: error) }
                if health.invoices.isEmpty { Text("Noch keine Rechnungen.").foregroundStyle(Palette.muted) }
                ForEach([HealthPhase.open, .inProgress, .held, .done], id: \.self) { phase in
                    if let list = byPhase[phase], !list.isEmpty {
                        Text(HealthText.phase(phase)).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted).padding(.top, 6)
                        ForEach(list) { MacInvoiceRow(status: $0) }
                    }
                }
            }
        }
        .sheet(isPresented: $creating) { HealthInvoiceForm(editing: nil) }
        .sheet(item: $claimSheet) { $0.form }
    }
}

private struct MacInvoiceRow: View {
    let status: HealthInvoiceStatus
    @State private var expanded = false
    @State private var editing = false
    @State private var claimSheet: HealthClaimSheet?
    @Environment(HealthModel.self) private var health

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(status.positions, id: \.position.id) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(line.position.code ?? "").foregroundStyle(Palette.muted).frame(width: 50, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(line.position.text)
                            Text(HealthPayer.allCases.compactMap { payer -> String? in
                                guard let claim = line.claims[payer], claim != .notNeeded else { return nil }
                                return "\(HealthText.payer(payer)): \(HealthText.claim(claim, expected: line.expected[payer] ?? 0))"
                            }.joined(separator: " · "))
                            .font(.callout).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Text(HealthText.money(line.position.amount)).monospacedDigit()
                    }
                }
                HStack(alignment: .firstTextBaseline) {
                    Text("Zurück \(HealthText.money(status.total.reimbursed)) · ausstehend \(HealthText.money(status.total.outstanding)) · Eigenanteil \(HealthText.money(status.ownShare))")
                        .font(.callout).foregroundStyle(Palette.muted)
                    Spacer()
                    Button("Bearbeiten") { editing = true }.buttonStyle(.link)
                }
                .padding(.top, 4)
                nextSteps
                history
            }
            .padding(.leading, 8).padding(.vertical, 6)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(status.invoice.practice)
                    Text([HealthText.day(status.invoice.invoiceDay), status.isPaid ? nil : "unbezahlt"].compactMap { $0 }.joined(separator: " · "))
                        .font(.callout).foregroundStyle(status.isPaid ? Palette.muted : Palette.orange)
                }
                Spacer()
                Text(HealthText.money(status.invoice.total)).monospacedDigit()
            }
        }
        .sheet(isPresented: $editing) { HealthInvoiceForm(editing: status.invoice) }
        .sheet(item: $claimSheet) { $0.form }
    }

    /// Nächster Schritt je Kostenträger, wie am iPhone.
    @ViewBuilder private var nextSteps: some View {
        let id = status.invoice.id
        HStack(spacing: 8) {
            ForEach(HealthPayer.allCases, id: \.self) { payer in
                if status.isSubmittable(to: payer) {
                    Button("Bei \(HealthText.payer(payer)) einreichen") {
                        claimSheet = .submission(payer: payer, invoiceIDs: [id], editing: nil)
                    }
                } else if status.isAwaitingDecision(from: payer) {
                    Button("Bescheid \(HealthText.payer(payer))") {
                        claimSheet = .decision(payer: payer, invoiceIDs: [id], editing: nil)
                    }
                }
            }
        }
        .controlSize(.small)
    }

    /// Einreichungen und Bescheide dieser Rechnung; ein Klick öffnet sie zum Bearbeiten oder Entfernen.
    @ViewBuilder private var history: some View {
        let id = status.invoice.id
        ForEach(health.decisions(for: id)) { decision in
            Button("Bescheid \(HealthText.payer(decision.payer)) · \(HealthText.day(decision.day))") {
                claimSheet = .decision(payer: decision.payer, invoiceIDs: [], editing: decision)
            }
            .buttonStyle(.link).font(.callout)
        }
        ForEach(health.submissions(for: id)) { submission in
            Button("Eingereicht \(HealthText.payer(submission.payer)) · \(HealthText.day(submission.day))") {
                claimSheet = .submission(payer: submission.payer, invoiceIDs: [], editing: submission)
            }
            .buttonStyle(.link).font(.callout)
        }
    }
}
