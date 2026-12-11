import SwiftUI

/// Bereich Gesundheit (#82): wie viel noch nicht zurück ist (je Kostenträger ein Balken), Fälliges, Rechnungen nach
/// Stand (Zu erledigen, In Bearbeitung, Zurückgehalten, Abgeschlossen eingeklappt), Einreichungen/Bescheide und
/// Beitragsrückerstattung.
struct DHealthAreaView: View {
    @Environment(HealthModel.self) private var health
    @Environment(DNavigation.self) private var nav
    @State private var showsDone = false

    var body: some View {
        DAreaPage(area: .gesundheit) {
            if let error = health.loadError { DWarningLine(text: "Gesundheitsdaten nicht vollständig lesbar: \(error)") }
            actions
            if !health.invoices.isEmpty { overview }
            if !health.tasks.isEmpty {
                section("Zu erledigen") {
                    PaperGroup {
                        ForEach(Array(health.tasks.enumerated()), id: \.element.id) { index, task in
                            if index > 0 { PaperDivider().padding(.leading, 60) }
                            DHealthTaskRow(task: task)
                        }
                    }
                }
            }
            invoices
            PaperGroup {
                PaperLinkRow(title: "Einreichungen und Bescheide", value: "\(health.submissions.count + health.decisions.count)",
                             symbol: "tray.full") { nav.push(.healthRecords) }
                PaperDivider().padding(.leading, 16)
                PaperLinkRow(title: "Beitragsrückerstattung", value: bonusValue, symbol: "arrow.uturn.backward.circle") {
                    nav.push(.healthBonus)
                }
            }
            .padding(.top, 6)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).foregroundStyle(Paper.ink).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            action("Scannen", "doc.viewfinder") { nav.present(.healthInvoice(nil, scan: true)) }
            action("Rechnung", "plus") { nav.present(.healthInvoice(nil, scan: false)) }
            action("Einreichen", "paperplane") { nav.present(.healthSubmission(payer: nil, invoiceIDs: [])) }
                .disabled(health.invoices.isEmpty)
            action("Bescheid", "envelope.open") { nav.present(.healthDecision(payer: nil, invoiceIDs: [], editing: nil)) }
                .disabled(health.invoices.isEmpty)
        }
        .disabled(health.store == nil)
    }

    private func action(_ title: String, _ symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.title3).foregroundStyle(PaperArea.gesundheit.dark)
                    .frame(width: 44, height: 44).background(PaperArea.gesundheit.light, in: .circle)
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(Paper.ink).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(Paper.card, in: .rect(cornerRadius: 18))
            .contentShape(.rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }

    private var overview: some View {
        section("Noch nicht zurück · \(HealthText.money(health.outstanding))\(health.loadError == nil ? "" : " (unvollständig)")") {
            PaperGroup {
                DHealthPayerSummary(payer: .beihilfe, amounts: health.amounts(.beihilfe))
                PaperDivider().padding(.leading, 16)
                DHealthPayerSummary(payer: .insurer, amounts: health.amounts(.insurer))
                let supplement = health.amounts(.supplement)
                if supplement != HealthAmounts() {
                    PaperDivider().padding(.leading, 16)
                    DHealthPayerSummary(payer: .supplement, amounts: supplement)
                }
            }
        }
    }

    @ViewBuilder private var invoices: some View {
        let byPhase = Dictionary(grouping: health.statuses, by: \.phase)
        if health.invoices.isEmpty {
            PaperFootnote("Noch keine Rechnungen. Scannen liest Praxis, Datum und Positionen aus einem Foto oder PDF.")
        }
        ForEach([HealthPhase.open, .inProgress, .held], id: \.self) { phase in
            if let list = byPhase[phase], !list.isEmpty {
                section(HealthText.phase(phase)) { invoiceGroup(list) }
            }
        }
        if let done = byPhase[.done], !done.isEmpty {
            PaperGroup {
                PaperDisclosureRow(title: "Abgeschlossen", summary: "", count: done.count, symbol: "checkmark.circle",
                                   expanded: $showsDone)
                if showsDone {
                    PaperDivider()
                    invoiceRows(done)
                }
            }
        }
    }

    private func invoiceGroup(_ list: [HealthInvoiceStatus]) -> some View {
        PaperGroup { invoiceRows(list) }
    }

    @ViewBuilder private func invoiceRows(_ list: [HealthInvoiceStatus]) -> some View {
        ForEach(Array(list.enumerated()), id: \.element.id) { index, status in
            if index > 0 { PaperDivider().padding(.leading, 16) }
            DHealthInvoiceLine(status: status) { nav.push(.healthInvoice(status.id)) }
        }
    }

    private var bonusValue: String {
        let year = Int(health.today.prefix(4)) ?? 0
        let verdict = health.bonusVerdict(year: year)
        return verdict.allHeldCount == 0 ? "nichts zurückgehalten" : "\(verdict.allHeldCount) zurückgehalten"
    }
}

/// Rechnung als Zeile: Praxis, Datum und Stand je Kostenträger, rechts der Betrag.
struct DHealthInvoiceLine: View {
    let status: HealthInvoiceStatus
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.invoice.practice).foregroundStyle(Paper.ink)
                    Text(detail).font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(HealthText.money(status.invoice.total)).foregroundStyle(Paper.ink).monospacedDigit()
                    if !status.isPaid {
                        Text("unbezahlt").font(.footnote.weight(.semibold)).foregroundStyle(Paper.overdue)
                    }
                }
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Paper.arrow)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minHeight: 60)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let payers = [HealthPayer.beihilfe, .insurer].map { "\(HealthText.payer($0)) \(Self.short(status.claims($0)))" }
        return ([HealthText.day(status.invoice.invoiceDay)] + payers).joined(separator: " · ")
    }

    /// Kurzer Stand über alle Positionen: „offen“, „eingereicht“, „erstattet“, „gekürzt“, „zurückgehalten“.
    static func short(_ claims: [HealthClaim]) -> String {
        if claims.contains(.notSubmitted) { return "offen" }
        if claims.contains(where: { if case .submitted = $0 { true } else { false } }) { return "eingereicht" }
        if claims.contains(.held) { return "zurückgehalten" }
        return "beschieden"
    }
}

/// Alle Einreichungen und Bescheide, neueste zuerst; Tippen öffnet sie zum Bearbeiten.
struct DHealthRecordsView: View {
    @Environment(HealthModel.self) private var health
    @Environment(DNavigation.self) private var nav

    var body: some View {
        List {
            Section("Bescheide") {
                if health.decisions.isEmpty { Text("Noch keine").foregroundStyle(Paper.secondary).paperRow() }
                ForEach(health.decisions) { decision in
                    Button { nav.present(.healthDecision(payer: decision.payer, invoiceIDs: [], editing: decision)) } label: {
                        DEntryLine(title: "\(HealthText.payer(decision.payer)) · \(HealthText.day(decision.day))",
                                   detail: practices(Set(decision.results.map(\.invoiceID))),
                                   trailing: HealthText.money(decision.results.reduce(Decimal(0)) { $0 + $1.reimbursed }))
                    }
                    .buttonStyle(.plain).paperRow()
                }
            }
            Section("Einreichungen") {
                if health.submissions.isEmpty { Text("Noch keine").foregroundStyle(Paper.secondary).paperRow() }
                ForEach(health.submissions) { submission in
                    Button { nav.present(.healthSubmission(payer: submission.payer, invoiceIDs: [], editing: submission)) } label: {
                        DEntryLine(title: "\(HealthText.payer(submission.payer)) · \(HealthText.day(submission.day))",
                                   detail: practices(Set(submission.invoiceIDs)),
                                   trailing: submission.invoiceIDs.count == 1 ? "1 Rechnung" : "\(submission.invoiceIDs.count) Rechnungen")
                    }
                    .buttonStyle(.plain).paperRow()
                }
            }
        }
        .paperList()
        .navigationTitle("Einreichungen und Bescheide")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func practices(_ ids: Set<UUID>) -> String {
        health.invoices.filter { ids.contains($0.id) }.map(\.practice).joined(separator: ", ")
    }
}

/// Beitragsrückerstattung je Jahr: möglichen Betrag eintragen, Atlas vergleicht mit den zurückgehaltenen Anteilen.
struct DHealthBonusView: View {
    @Environment(HealthModel.self) private var health
    @Environment(DNavigation.self) private var nav
    @State private var editingYear: Int?
    @State private var amountText = ""
    @State private var error: String?

    var body: some View {
        let current = Int(health.today.prefix(4)) ?? 2026
        let years = Array(Set([current, current - 1] + health.invoices.map(\.serviceYear) + health.bonusYears.map(\.year)))
            .filter { $0 > 2000 }.sorted(by: >)
        List {
            ForEach(years, id: \.self) { year in
                let verdict = health.bonusVerdict(year: year)
                Section(String(year)) {
                    PaperFieldRow("Mögliche Rückerstattung") {
                        Button(HealthText.money(health.bonus(year: year)?.amount)) {
                            amountText = health.bonus(year: year).map { HealthText.moneyInput($0.amount) } ?? ""
                            editingYear = year
                        }
                        .font(.body.weight(.semibold)).monospacedDigit()
                    }
                    .listRowInsets(EdgeInsets()).paperRow()
                    PaperFieldRow("Zurückgehalten") {
                        PaperValueText(text: verdict.allHeldCount == 0 ? "—" : "\(HealthText.money(verdict.allHeld)) · \(verdict.allHeldCount)")
                    }
                    .listRowInsets(EdgeInsets()).paperRow()
                    if verdict.allHeld != verdict.held {
                        PaperFieldRow("davon schadet nicht") { PaperValueText(text: HealthText.money(verdict.allHeld - verdict.held)) }
                            .listRowInsets(EdgeInsets()).paperRow()
                    }
                    Text(HealthText.bonus(verdict)).font(.footnote)
                        .foregroundStyle(verdict.kind == .alreadyLost || verdict.kind == .submitPays ? Paper.overdue : Paper.secondary)
                        .paperRow()
                }
            }
            Section {
            } footer: {
                Text("Barmenia zahlt zurück, wenn im Kalenderjahr keine Leistung bezogen wurde. Vorsorge, Schutzimpfungen und Zahnprophylaxe schaden nicht, wenn das auf der Rechnung erkennbar ist. Den möglichen Betrag nennt die Barmenia (je nach leistungsfreien Jahren 1 bis 3 Monatsbeiträge).")
            }
        }
        .paperList()
        .navigationTitle("Beitragsrückerstattung")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Mögliche Rückerstattung \(editingYear.map(String.init) ?? "")",
               isPresented: Binding(get: { editingYear != nil }, set: { if !$0 { editingYear = nil } })) {
            TextField("Betrag in €", text: $amountText).keyboardType(.decimalPad)
            Button("Sichern") { save() }
            Button("Entfernen", role: .destructive) { save(remove: true) }
            Button("Abbrechen", role: .cancel) { editingYear = nil }
        }
        .saveErrorAlert($error)
    }

    private func save(remove: Bool = false) {
        guard let year = editingYear else { return }
        editingYear = nil
        do {
            if remove { try health.setBonus(year: year, amount: nil); return }
            guard let value = HealthText.parseMoney(amountText), value >= 0 else {
                error = "Betrag in Euro eingeben, z. B. 320,50."
                return
            }
            try health.setBonus(year: year, amount: value)
        } catch { self.error = error.localizedDescription }
    }
}
