import SwiftUI

/// Kostenträger-Auswahl der Einreichung: „Beide“ legt je eine Einreichung bei Beihilfe und Barmenia an.
private enum DSubmissionTarget: Hashable {
    case one(HealthPayer), both
    var payers: [HealthPayer] {
        switch self { case .one(let payer): [payer]; case .both: [.beihilfe, .insurer] }
    }
}

/// Einreichung (#82): mehrere Rechnungen zusammen bei Beihilfe, Barmenia, beiden oder der Ergänzung. Vorgeschlagen
/// werden Rechnungen, die beim gewählten Kostenträger noch offen (bzw. bei der Ergänzung nachzureichen) sind.
struct DHealthSubmissionSheet: View {
    let payer: HealthPayer?
    let invoiceIDs: [UUID]
    let editing: HealthSubmission?
    @Environment(HealthModel.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var target: DSubmissionTarget = .both
    @State private var day = Date.now
    @State private var selected: Set<UUID> = []
    @State private var note = ""
    @State private var loaded = false
    @State private var confirmDelete = false
    @State private var error: String?

    var body: some View {
        PaperSheet(kicker: "Gesundheit · Einreichung", title: editing == nil ? "Einreichen" : "Einreichung bearbeiten",
                   closeLabel: "Abbrechen") {
            if editing == nil {
                PaperSegments(label: "Kostenträger", options: [(.both, "Beide"), (.one(.beihilfe), "Beihilfe"),
                                                                (.one(.insurer), "Barmenia"), (.one(.supplement), "Ergänzung")],
                              selection: $target)
            } else if let editing {
                PaperFootnote("Eingereicht bei \(HealthText.payer(editing.payer)).")
            }
            PaperGroup {
                PaperFieldRow("Eingereicht am") {
                    DatePicker("Eingereicht am", selection: $day, in: ...Date.now, displayedComponents: .date).labelsHidden()
                }
            }
            invoiceList
            PaperGroup {
                TextField("Notiz", text: $note, axis: .vertical).lineLimit(1...4)
                    .padding(.horizontal, 16).padding(.vertical, 14).frame(minHeight: 52, alignment: .leading)
            }
            if editing != nil { PaperDestructiveButton(title: "Einreichung entfernen") { confirmDelete = true } }
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: selected.isEmpty || health.store == nil) { save() }
        }
        .presentationDetents([.large])
        .environment(\.timeZone, HealthDay.calendar.timeZone)
        .confirmationDialog("Einreichung entfernen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) {
                guard let editing else { return }
                do { try health.deleteSubmission(editing.id, basedOn: editing); dismiss() } catch { self.error = error.localizedDescription }
            }
        } message: { Text("Die Rechnungen gelten dann bei diesem Kostenträger wieder als nicht eingereicht.") }
        .onAppear(perform: load)
        .saveErrorAlert($error)
    }

    private var payers: [HealthPayer] { editing.map { [$0.payer] } ?? target.payers }

    /// Offen beim gewählten Kostenträger, dazu bereits gewählte und bei Bearbeitung die enthaltenen Rechnungen.
    private var candidates: [HealthInvoiceStatus] {
        health.statuses.filter { status in
            selected.contains(status.id) || payers.contains { status.isSubmittable(to: $0) }
        }
    }

    @ViewBuilder private var invoiceList: some View {
        let list = candidates
        VStack(alignment: .leading, spacing: 8) {
            Text("Rechnungen").font(.headline)
            if list.isEmpty {
                PaperFootnote("Keine offenen Rechnungen für diesen Kostenträger.")
            } else {
                PaperGroup {
                    ForEach(Array(list.enumerated()), id: \.element.id) { index, status in
                        if index > 0 { PaperDivider().padding(.leading, 60) }
                        let on = selected.contains(status.id)
                        PaperRow(control: .check(done: on, label: on ? "Abwählen" : "Auswählen") { toggle(status.id) },
                                 title: status.invoice.practice, subtitle: subtitle(status),
                                 trailing: HealthText.money(amount(status)), onOpen: { toggle(status.id) })
                    }
                }
            }
        }
    }

    private func subtitle(_ status: HealthInvoiceStatus) -> String {
        var parts = [HealthText.day(status.invoice.invoiceDay)]
        if status.invoice.insurerHeld && payers.contains(.insurer) { parts.append("zurückgehalten") }
        if status.invoice.bonusNeutral { parts.append("schadet der Rückerstattung nicht") }
        return parts.joined(separator: " · ")
    }

    /// Erwarteter Anteil der gewählten Kostenträger.
    private func amount(_ status: HealthInvoiceStatus) -> Decimal {
        payers.reduce(Decimal(0)) { sum, payer in
            sum + status.positions.reduce(Decimal(0)) { $0 + ($1.expected[payer] ?? 0) }
        }
    }

    private func toggle(_ id: UUID) {
        withAnimation(.snappy) { if selected.contains(id) { selected.remove(id) } else { selected.insert(id) } }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let editing {
            day = (try? HealthDay.date(editing.day)) ?? .now
            selected = Set(editing.invoiceIDs); note = editing.note ?? ""
        } else {
            if let payer { target = .one(payer) }
            selected = Set(invoiceIDs)
        }
    }

    private func save() {
        let ids = health.invoices.map(\.id).filter(selected.contains)
        do {
            if var submission = editing {
                submission.day = HealthDay.string(day); submission.invoiceIDs = ids; submission.note = note
                try health.saveSubmission(submission, basedOn: editing)
            } else {
                for payer in payers {
                    try health.saveSubmission(HealthSubmission(payer: payer, day: HealthDay.string(day), invoiceIDs: ids, note: note))
                }
            }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

/// Bescheid bzw. Leistungsabrechnung (#82): deckt mehrere Rechnungen ab. Vorbefüllt ist „alles wie erwartet“;
/// geändert werden nur die Ausnahmen (Betrag laut Bescheid und Grund). Bei der Beihilfe gehen Fehlbeträge an die
/// Ergänzung, außer der Schalter ist aus (z. B. Rückfrage, stattdessen erneut einreichen).
struct DHealthDecisionSheet: View {
    let payer: HealthPayer?
    let invoiceIDs: [UUID]
    let editing: HealthDecision?
    @Environment(HealthModel.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var chosenPayer: HealthPayer = .beihilfe
    @State private var day = Date.now
    @State private var reference = ""
    @State private var selected: [UUID] = []
    /// Betrag laut Bescheid je Position (Text) und Grund.
    @State private var amounts: [UUID: String] = [:]
    @State private var reasons: [UUID: String] = [:]
    /// Beim Bearbeiten nur die Positionen des Bescheids; später hinzugekommene Positionen erst nach ausdrücklicher
    /// Aufnahme. Nach einem Scan nur zugeordnete Positionen. `nil`: neuer Bescheid von Hand, alle Positionen.
    @State private var included: Set<UUID>?
    @State private var reading = false
    @State private var forwards = true
    @State private var note = ""
    @State private var loaded = false
    @State private var confirmDelete = false
    @State private var error: String?

    var body: some View {
        PaperSheet(kicker: "Gesundheit · Bescheid", title: editing == nil ? "Bescheid erfassen" : "Bescheid bearbeiten",
                   closeLabel: "Abbrechen") {
            if editing == nil && chosenPayer != .supplement && !selected.isEmpty {
                HealthDecisionScanButton(payer: chosenPayer, selected: selected, reading: $reading,
                                         day: $day, reference: $reference, forwards: $forwards,
                                         amounts: $amounts, reasons: $reasons, included: $included)
                    .id(chosenPayer)
            }
            fields.disabled(reading)
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: reading || results == nil || results?.isEmpty == true || health.store == nil) { save() }
        }
        .presentationDetents([.large])
        .environment(\.timeZone, HealthDay.calendar.timeZone)
        .confirmationDialog("Bescheid entfernen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) {
                guard let editing else { return }
                do { try health.deleteDecision(editing.id, basedOn: editing); dismiss() } catch { self.error = error.localizedDescription }
            }
        }
        .onAppear(perform: load)
        .onChange(of: chosenPayer) {
            // Nur bei neuen Bescheiden (dort ist der Kostenträger wählbar): Beträge gelten je Kostenträger und werden
            // neu aus dem Erwarteten vorbefüllt. Beim Bearbeiten setzt `load()` den Kostenträger; die geladenen
            // Beträge und Gründe bleiben (Codex-Nachprüfung #82).
            guard editing == nil else { return }
            if included != nil { reference = ""; day = .now; forwards = true }
            included = nil
            amounts = [:]; reasons = [:]
            selected = waitingInvoices.map(\.id).filter { invoiceIDs.contains($0) || invoiceIDs.isEmpty }
        }
        .saveErrorAlert($error)
    }

    @ViewBuilder private var fields: some View {
        if editing == nil {
            PaperSegments(label: "Kostenträger", options: [(.beihilfe, "Beihilfe"), (.insurer, "Barmenia"), (.supplement, "Ergänzung")],
                          selection: $chosenPayer)
        }
        PaperGroup {
            PaperFieldRow("Datum") {
                DatePicker("Datum", selection: $day, in: ...Date.now, displayedComponents: .date).labelsHidden()
            }
            PaperDivider().padding(.leading, 16)
            TextField("Zeichen oder Abrechnungsnummer (optional)", text: $reference)
                .padding(.horizontal, 16).frame(minHeight: 52)
        }
        invoicePicker
        ForEach(selected, id: \.self) { id in
            if let status = health.status(id) { invoiceBlock(status) }
        }
        if chosenPayer == .beihilfe {
            PaperGroup {
                Toggle(isOn: $forwards) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Rest an die Ergänzung")
                        Text("Legt „Ergänzung nachreichen“ an. Aus, wenn stattdessen erneut bei der Beihilfe eingereicht wird.")
                            .font(.footnote).foregroundStyle(Paper.secondary)
                    }
                }
                .tint(Paper.running).padding(.horizontal, 16).frame(minHeight: 60)
            }
        }
        PaperGroup {
            TextField("Notiz", text: $note, axis: .vertical).lineLimit(1...4)
                .padding(.horizontal, 16).padding(.vertical, 14).frame(minHeight: 52, alignment: .leading)
        }
        if editing != nil { PaperDestructiveButton(title: "Bescheid entfernen") { confirmDelete = true } }
    }

    /// Rechnungen, die beim Kostenträger auf einen Bescheid warten.
    private var waitingInvoices: [HealthInvoiceStatus] {
        health.statuses.filter { status in
            status.isAwaitingDecision(from: chosenPayer)
        }
    }

    @ViewBuilder private var invoicePicker: some View {
        let others = (waitingInvoices + health.statuses).reduce(into: [HealthInvoiceStatus]()) { list, status in
            if !list.contains(where: { $0.id == status.id }) && !selected.contains(status.id) { list.append(status) }
        }
        let waitingIDs = Set(waitingInvoices.map(\.id))
        Menu {
            ForEach(others) { status in
                Button("\(status.invoice.practice) · \(HealthText.day(status.invoice.invoiceDay))\(waitingIDs.contains(status.id) ? " · eingereicht" : "")") {
                    withAnimation(.snappy) {
                        selected.append(status.id)
                        if editing != nil { included?.formUnion(status.positions.map(\.position.id)) }
                    }
                }
            }
        } label: {
            Label(selected.isEmpty ? "Rechnung wählen" : "Weitere Rechnung", systemImage: "plus")
                .foregroundStyle(Paper.secondary)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).padding(.horizontal, 16)
                .background(Paper.card, in: .rect(cornerRadius: 22))
        }
        .disabled(others.isEmpty)
    }

    private func invoiceBlock(_ status: HealthInvoiceStatus) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(status.invoice.practice).font(.headline)
                Spacer()
                Button("Alles wie erwartet") { fillExpected(status) }.font(.subheadline.weight(.semibold))
                Button { withAnimation(.snappy) { removeInvoice(status) } } label: {
                    Image(systemName: "minus.circle.fill").foregroundStyle(Paper.outline)
                }
                .buttonStyle(.plain).accessibilityLabel("Rechnung entfernen")
            }
            PaperGroup {
                ForEach(Array(status.positions.enumerated()), id: \.element.position.id) { index, line in
                    if index > 0 { PaperDivider().padding(.leading, 16) }
                    if isIncluded(line.position.id) {
                        positionRow(line)
                    } else {
                        Button { included?.insert(line.position.id) } label: {
                            Label("\(line.position.text) · nicht im Bescheid, aufnehmen", systemImage: "plus.circle")
                                .font(.footnote).foregroundStyle(Paper.secondary)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.horizontal, 16)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func removeInvoice(_ status: HealthInvoiceStatus) {
        selected.removeAll { $0 == status.id }
        guard editing == nil else { return }
        for id in status.positions.map(\.position.id) {
            excludePosition(id)
        }
    }

    private func excludePosition(_ id: UUID) {
        amounts[id] = nil
        reasons[id] = nil
        included?.remove(id)
    }

    private func isIncluded(_ id: UUID) -> Bool { included?.contains(id) ?? true }

    private func positionRow(_ line: HealthPositionStatus) -> some View {
        let id = line.position.id
        let expected = line.expected[chosenPayer] ?? 0
        let text = amounts[id] ?? HealthText.moneyInput(expected)
        let value = HealthText.parseMoney(text)
        let differs = value != nil && value != expected
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text([line.position.code, line.position.text].compactMap { $0 }.joined(separator: " · "))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("erwartet \(HealthText.money(expected))").font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                TextField("0,00", text: Binding(get: { text }, set: { amounts[id] = $0 }))
                    .keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).monospacedDigit()
                    .font(.body.weight(differs ? .semibold : .regular))
                    .foregroundStyle(value == nil ? Paper.overdue : differs ? Paper.overdue : Paper.ink)
                    .frame(width: 96)
                if editing == nil, included != nil {
                    Button {
                        excludePosition(id)
                    } label: {
                        Image(systemName: "minus.circle")
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Aus dem Bescheid nehmen: \(line.position.text)")
                }
            }
            if differs {
                TextField("Grund laut Bescheid", text: Binding(get: { reasons[id] ?? "" }, set: { reasons[id] = $0 }))
                    .font(.footnote)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private func fillExpected(_ status: HealthInvoiceStatus) {
        if editing == nil { included?.formUnion(status.positions.map(\.position.id)) }
        for line in status.positions {
            amounts[line.position.id] = HealthText.moneyInput(line.expected[chosenPayer] ?? 0)
            reasons[line.position.id] = nil
        }
    }

    /// nil, wenn ein Betrag unlesbar ist.
    private var results: [HealthResult]? {
        var list: [HealthResult] = []
        for id in selected {
            guard let status = health.status(id) else { continue }
            for line in status.positions where isIncluded(line.position.id) {
                let expected = line.expected[chosenPayer] ?? 0
                guard let value = HealthText.parseMoney(amounts[line.position.id] ?? HealthText.moneyInput(expected)) else { return nil }
                list.append(HealthResult(invoiceID: id, positionID: line.position.id, reimbursed: value,
                                         reason: value == expected ? nil : reasons[line.position.id]))
            }
        }
        return list
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let editing {
            chosenPayer = editing.payer
            day = (try? HealthDay.date(editing.day)) ?? .now
            reference = editing.reference ?? ""; note = editing.note ?? ""; forwards = editing.forwardsShortfall
            var order: [UUID] = []
            for result in editing.results {
                if !order.contains(result.invoiceID) { order.append(result.invoiceID) }
                amounts[result.positionID] = HealthText.moneyInput(result.reimbursed)
                reasons[result.positionID] = result.reason
            }
            selected = order
            included = Set(editing.results.map(\.positionID))
        } else {
            if let payer { chosenPayer = payer }
            selected = invoiceIDs.isEmpty ? waitingInvoices.map(\.id) : invoiceIDs
        }
    }

    private func save() {
        guard let results, !results.isEmpty else { return }
        var decision = editing ?? HealthDecision(payer: chosenPayer, day: HealthDay.string(day), results: [])
        decision.day = HealthDay.string(day); decision.reference = reference; decision.results = results
        decision.forwardsShortfall = chosenPayer == .beihilfe ? forwards : true
        decision.note = note
        do { try health.saveDecision(decision, basedOn: editing); dismiss() } catch { self.error = error.localizedDescription }
    }
}
