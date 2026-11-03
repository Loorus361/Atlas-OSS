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

/// Rechnungen nach Stand; aufklappbar mit Summen, Stand je Kostenträger samt nächstem Schritt und Positionen.
private struct HealthInvoicesPage: View {
    @Environment(HealthModel.self) private var health
    @State private var creating = false
    @State private var claimSheet: HealthClaimSheet?
    /// Auf der Seite statt in der Zeile: Eine Rechnung bleibt offen, wenn sie die Gruppe wechselt.
    @State private var expanded: Set<UUID> = []

    var body: some View {
        let byPhase = Dictionary(grouping: health.statuses, by: \.phase)
        Surface(padding: 24) {
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        title
                        Spacer(minLength: 16)
                        actions
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        title
                        HStack(spacing: 8) { actions }
                    }
                }
                if let error = health.loadError { HealthLoadError(text: error) }
                if health.invoices.isEmpty { Text("Noch keine Rechnungen.").foregroundStyle(Palette.muted) }
                ForEach([HealthPhase.open, .inProgress, .held, .done], id: \.self) { phase in
                    if let list = byPhase[phase], !list.isEmpty {
                        Text(HealthText.phase(phase)).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted).padding(.top, 8)
                        VStack(spacing: 0) {
                            ForEach(list) { status in
                                if status.id != list.first?.id { Divider() }
                                MacInvoiceRow(status: status, expanded: Binding(
                                    get: { expanded.contains(status.id) },
                                    set: { if $0 { expanded.insert(status.id) } else { expanded.remove(status.id) } }))
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $creating) { HealthInvoiceForm(editing: nil) }
        .sheet(item: $claimSheet) { $0.form }
    }

    private var title: some View {
        Label("Rechnungen", systemImage: "doc.text").font(.title2.weight(.semibold)).fixedSize()
    }

    @ViewBuilder private var actions: some View {
        if !health.invoices.isEmpty {
            Button("Einreichen", systemImage: "paperplane") { claimSheet = .submission(payer: nil, invoiceIDs: [], editing: nil) }
                .buttonStyle(AtlasButtonStyle()).disabled(health.store == nil).fixedSize()
            Button("Bescheid erfassen", systemImage: "envelope.open") { claimSheet = .decision(payer: nil, invoiceIDs: [], editing: nil) }
                .buttonStyle(AtlasButtonStyle()).disabled(health.store == nil).fixedSize()
        }
        Button("Rechnung erfassen", systemImage: "plus") { creating = true }
            .buttonStyle(AtlasButtonStyle(prominent: true)).disabled(health.store == nil).fixedSize()
    }
}

private struct MacInvoiceRow: View {
    let status: HealthInvoiceStatus
    @Binding var expanded: Bool
    @State private var editing = false
    @State private var claimSheet: HealthClaimSheet?

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 14) {
                summary
                VStack(spacing: 0) {
                    let payers = HealthPayer.allCases.filter { $0 != .supplement || status.amounts[.supplement] != HealthAmounts() }
                    ForEach(payers, id: \.self) { payer in
                        if payer != payers.first { Divider() }
                        MacPayerLine(payer: payer, status: status) { claimSheet = $0 }
                    }
                }
                .background(Palette.fill, in: .rect(cornerRadius: 10))
                positions
            }
            .padding(.top, 10).padding(.bottom, 14)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(status.invoice.practice).fontWeight(.medium)
                    Text([HealthText.day(status.invoice.invoiceDay), status.isPaid ? nil : "unbezahlt"].compactMap { $0 }.joined(separator: " · "))
                        .font(.callout).foregroundStyle(status.isPaid ? Palette.muted : Palette.orange)
                }
                Spacer()
                Text(HealthText.money(status.invoice.total)).fontWeight(.medium).monospacedDigit()
            }
            .padding(.vertical, 8)
            .contentShape(.rect)
            .onTapGesture { withAnimation(.snappy) { expanded.toggle() } }
        }
        .sheet(isPresented: $editing) { HealthInvoiceForm(editing: status.invoice) }
        .sheet(item: $claimSheet) { $0.form }
    }

    private var summary: some View {
        HStack(alignment: .firstTextBaseline, spacing: 28) {
            metric("Zurück", status.total.reimbursed)
            metric("Ausstehend", status.total.outstanding)
            metric("Eigenanteil", status.ownShare)
            Spacer()
            Button("Bearbeiten") { editing = true }.controlSize(.small)
        }
    }

    private func metric(_ label: String, _ amount: Decimal) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption).foregroundStyle(Palette.muted)
            Text(HealthText.money(amount)).monospacedDigit()
        }
    }

    private var positions: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
            ForEach(status.positions, id: \.position.id) { line in
                GridRow(alignment: .firstTextBaseline) {
                    Text(line.position.code ?? "–").monospacedDigit().foregroundStyle(Palette.muted)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(line.position.text).fixedSize(horizontal: false, vertical: true)
                        if status.positions.count > 1 {
                            Text(claimLine(line)).font(.callout).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .gridColumnAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    Text(line.position.factor.map { "\(HealthText.factorInput($0))-fach" } ?? "")
                        .font(.callout).monospacedDigit().foregroundStyle(Palette.muted)
                    Text(HealthText.money(line.position.amount)).monospacedDigit().gridColumnAlignment(.trailing)
                }
            }
        }
        .padding(.horizontal, 12)
    }

    /// Nur bei mehreren Positionen; bei einer steht derselbe Stand schon je Kostenträger.
    private func claimLine(_ line: HealthPositionStatus) -> String {
        HealthPayer.allCases.compactMap { payer -> String? in
            guard let claim = line.claims[payer], claim != .notNeeded else { return nil }
            return "\(HealthText.payer(payer)): \(HealthText.claim(claim, expected: line.expected[payer] ?? 0))"
        }.joined(separator: " · ")
    }
}

/// Ein Kostenträger einer Rechnung: Stand, bisherige Vorgänge und der nächste Schritt.
private struct MacPayerLine: View {
    let payer: HealthPayer
    let status: HealthInvoiceStatus
    let present: (HealthClaimSheet) -> Void
    @Environment(HealthModel.self) private var health

    var body: some View {
        let id = status.invoice.id
        let decisions = health.decisions(for: id).filter { $0.payer == payer }
        let submissions = health.submissions(for: id).filter { $0.payer == payer }
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(HealthText.payer(payer)).fontWeight(.medium).frame(width: 78, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(statusText).foregroundStyle(statusColor).fixedSize(horizontal: false, vertical: true)
                if !decisions.isEmpty || !submissions.isEmpty {
                    HStack(spacing: 12) {
                        ForEach(decisions) { decision in
                            historyLink("Bescheid \(HealthText.day(decision.day))") {
                                present(.decision(payer: payer, invoiceIDs: [], editing: decision))
                            }
                        }
                        ForEach(submissions) { submission in
                            historyLink("Eingereicht \(HealthText.day(submission.day))") {
                                present(.submission(payer: payer, invoiceIDs: [], editing: submission))
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 8)
            action
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
    }

    private func historyLink(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.callout).foregroundStyle(Palette.muted).underline(color: Palette.muted.opacity(0.5))
        }
        .buttonStyle(.plain).help("Öffnen und bearbeiten")
    }

    @ViewBuilder private var action: some View {
        let id = status.invoice.id
        if status.isSubmittable(to: payer) {
            Button("Einreichen") { present(.submission(payer: payer, invoiceIDs: [id], editing: nil)) }
                .controlSize(.small).accessibilityLabel("Bei \(HealthText.payer(payer)) einreichen")
        } else if status.isAwaitingDecision(from: payer) {
            Button("Bescheid erfassen") { present(.decision(payer: payer, invoiceIDs: [id], editing: nil)) }
                .controlSize(.small).accessibilityLabel("Bescheid \(HealthText.payer(payer)) erfassen")
        }
    }

    /// Bei gleichem Stand aller Positionen dessen Wortlaut, sonst die Beträge.
    private var statusText: String {
        let claims = status.claims(payer)
        let total = status.positions.reduce(Decimal(0)) { $0 + ($1.expected[payer] ?? 0) }
        guard let first = claims.first else { return "—" }
        switch first {
        case .notSubmitted, .held, .due:
            if claims.allSatisfy({ $0 == first }) { return HealthText.claim(first, expected: total) }
        case .submitted:
            // Der Tag steht schon im Vorgang darunter.
            if claims.allSatisfy({ $0 == first }) { return "Bescheid steht aus · \(HealthText.money(total))" }
        case .settled:
            if claims.allSatisfy(\.isSettled) {
                let sum = status.positions.reduce(Decimal(0)) { $0 + $1.reimbursed(payer) }
                return HealthText.claim(.settled(reimbursed: sum, reason: nil, day: ""), expected: total)
            }
        case .notNeeded: break
        }
        return HealthText.amounts(status.amounts[payer] ?? HealthAmounts())
    }

    private var statusColor: Color {
        let claims = status.claims(payer)
        if claims.contains(.due) { return Palette.orange }
        guard !claims.isEmpty, claims.allSatisfy(\.isSettled) else { return Palette.ink }
        // Gekürzt oder abgelehnt bleibt sichtbar, auch wenn die Ergänzung den Rest übernimmt.
        let complete = status.positions.allSatisfy { $0.reimbursed(payer) >= ($0.expected[payer] ?? 0) }
        return complete ? Palette.green : Palette.orange
    }
}
