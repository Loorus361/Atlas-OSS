import SwiftUI

/// Einreichung oder Bescheid als Blatt, von der Rechnungsseite und aus der einzelnen Rechnung geöffnet.
enum HealthClaimSheet: Identifiable {
    case submission(payer: HealthPayer?, invoiceIDs: [UUID], editing: HealthSubmission?)
    case decision(payer: HealthPayer?, invoiceIDs: [UUID], editing: HealthDecision?)

    var id: String {
        switch self {
        case .submission(let payer, let ids, let editing): "s\(payer?.rawValue ?? "")\(ids)\(editing?.id.uuidString ?? "")"
        case .decision(let payer, let ids, let editing): "d\(payer?.rawValue ?? "")\(ids)\(editing?.id.uuidString ?? "")"
        }
    }

    @ViewBuilder var form: some View {
        switch self {
        case .submission(let payer, let ids, let editing): HealthSubmissionForm(payer: payer, invoiceIDs: ids, editing: editing)
        case .decision(let payer, let ids, let editing): HealthDecisionForm(payer: payer, invoiceIDs: ids, editing: editing)
        }
    }
}

/// „Beide“ legt je eine Einreichung bei Beihilfe und Barmenia an.
private enum HealthSubmissionTarget: Hashable {
    case one(HealthPayer), both
    var payers: [HealthPayer] {
        switch self { case .one(let payer): [payer]; case .both: [.beihilfe, .insurer] }
    }
}

/// Einreichung wie am iPhone (DHealthSubmissionSheet): mehrere Rechnungen zusammen; vorgeschlagen werden Rechnungen, die
/// beim gewählten Kostenträger noch offen oder nachzureichen sind.
struct HealthSubmissionForm: View {
    let payer: HealthPayer?
    let invoiceIDs: [UUID]
    let editing: HealthSubmission?
    @Environment(HealthModel.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var target: HealthSubmissionTarget = .both
    @State private var day = Date.now
    @State private var selected: Set<UUID> = []
    @State private var note = ""
    @State private var loaded = false
    @State private var confirmDelete = false
    @State private var validation: String?

    private var payers: [HealthPayer] { editing.map { [$0.payer] } ?? target.payers }

    private var candidates: [HealthInvoiceStatus] {
        health.statuses.filter { status in
            selected.contains(status.id) || payers.contains { status.isSubmittable(to: $0) }
        }
    }

    var body: some View {
        FormSheet(title: editing == nil ? "Einreichen" : "Einreichung bearbeiten",
                  subtitle: editing.map { "Eingereicht bei \(HealthText.payer($0.payer))" },
                  width: 560, height: 560, validation: validation, primaryTitle: "Sichern",
                  primaryDisabled: selected.isEmpty || health.store == nil, primary: save) {
            Section {
                if editing == nil {
                    Picker("Kostenträger", selection: $target) {
                        Text("Beide").tag(HealthSubmissionTarget.both)
                        ForEach(HealthPayer.allCases, id: \.self) { Text(HealthText.payer($0)).tag(HealthSubmissionTarget.one($0)) }
                    }
                    .pickerStyle(.segmented)
                }
                DatePicker("Eingereicht am", selection: $day, in: ...Date.now, displayedComponents: .date)
                    .environment(\.timeZone, HealthDay.calendar.timeZone)
            }
            Section("Rechnungen") {
                if candidates.isEmpty {
                    Text("Keine offenen Rechnungen für diesen Kostenträger.").foregroundStyle(Palette.muted)
                }
                ForEach(candidates) { status in
                    Toggle(isOn: Binding(get: { selected.contains(status.id) }, set: { on in
                        if on { selected.insert(status.id) } else { selected.remove(status.id) }
                    })) {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(status.invoice.practice)
                                Text(subtitle(status)).font(.callout).foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            Text(HealthText.money(amount(status))).monospacedDigit()
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }
            Section {
                TextField("Notiz", text: $note, prompt: Text("Optional"), axis: .vertical).lineLimit(1...4)
                if editing != nil {
                    Button("Einreichung entfernen", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .confirmationDialog("Einreichung entfernen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) {
                guard let editing else { return }
                do { try health.deleteSubmission(editing.id, basedOn: editing); dismiss() } catch { validation = error.localizedDescription }
            }
        } message: { Text("Die Rechnungen gelten dann bei diesem Kostenträger wieder als nicht eingereicht.") }
        .onAppear(perform: load)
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
        } catch { validation = error.localizedDescription }
    }
}

/// Bescheid wie am iPhone (DHealthDecisionSheet): deckt mehrere Rechnungen ab, vorbefüllt ist „alles wie erwartet“;
/// geändert werden nur die Ausnahmen. Bei der Beihilfe gehen Fehlbeträge an die Ergänzung, außer der Schalter ist aus.
struct HealthDecisionForm: View {
    let payer: HealthPayer?
    let invoiceIDs: [UUID]
    let editing: HealthDecision?
    @Environment(HealthModel.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var chosenPayer: HealthPayer = .beihilfe
    @State private var day = Date.now
    @State private var reference = ""
    @State private var selected: [UUID] = []
    @State private var amounts: [UUID: String] = [:]
    @State private var reasons: [UUID: String] = [:]
    /// Beim Bearbeiten nur die Positionen des Bescheids; später hinzugekommene erst nach ausdrücklicher Aufnahme.
    /// `nil`: manuell erfasster neuer Bescheid. Nach einem Scan nur die zugeordneten Positionen.
    @State private var included: Set<UUID>?
    @State private var reading = false
    @State private var forwards = true
    @State private var note = ""
    @State private var loaded = false
    @State private var confirmDelete = false
    @State private var validation: String?

    var body: some View {
        FormSheet(title: editing == nil ? "Bescheid erfassen" : "Bescheid bearbeiten",
                  subtitle: editing.map { HealthText.payer($0.payer) },
                  width: 640, height: 680, validation: validation, primaryTitle: "Sichern",
                  primaryDisabled: reading || results == nil || results?.isEmpty == true || health.store == nil, primary: save) {
            if editing == nil && chosenPayer != .supplement && !selected.isEmpty {
                HealthDecisionScanButton(payer: chosenPayer, selected: selected, reading: $reading,
                                         day: $day, reference: $reference, forwards: $forwards,
                                         amounts: $amounts, reasons: $reasons, included: $included)
                    .id(chosenPayer)
            }
            fields.disabled(reading)
        }
        .confirmationDialog("Bescheid entfernen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) {
                guard let editing else { return }
                do { try health.deleteDecision(editing.id, basedOn: editing); dismiss() } catch { validation = error.localizedDescription }
            }
        }
        .onAppear(perform: load)
        .onChange(of: chosenPayer) {
            // Nur bei neuen Bescheiden: Beträge gelten je Kostenträger und werden neu aus dem Erwarteten vorbefüllt.
            guard editing == nil else { return }
            if included != nil { reference = ""; day = .now; forwards = true }
            included = nil
            amounts = [:]; reasons = [:]
            selected = waitingInvoices.map(\.id).filter { invoiceIDs.contains($0) || invoiceIDs.isEmpty }
        }
    }

    @ViewBuilder private var fields: some View {
        Section {
            if editing == nil {
                Picker("Kostenträger", selection: $chosenPayer) {
                    ForEach(HealthPayer.allCases, id: \.self) { Text(HealthText.payer($0)).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            DatePicker("Datum", selection: $day, in: ...Date.now, displayedComponents: .date)
                .environment(\.timeZone, HealthDay.calendar.timeZone)
            TextField("Zeichen oder Abrechnungsnummer", text: $reference, prompt: Text("Optional"))
            invoicePicker
        }
        ForEach(selected, id: \.self) { id in
            if let status = health.status(id) { invoiceBlock(status) }
        }
        Section {
            if chosenPayer == .beihilfe {
                Toggle(isOn: $forwards) {
                    Text("Rest an die Ergänzung")
                    Text("Legt „Ergänzung nachreichen“ an. Aus, wenn stattdessen erneut bei der Beihilfe eingereicht wird.")
                }
            }
            TextField("Notiz", text: $note, prompt: Text("Optional"), axis: .vertical).lineLimit(1...4)
            if editing != nil {
                Button("Bescheid entfernen", role: .destructive) { confirmDelete = true }
            }
        }
    }

    /// Rechnungen, die beim Kostenträger auf einen Bescheid warten.
    private var waitingInvoices: [HealthInvoiceStatus] {
        health.statuses.filter { $0.isAwaitingDecision(from: chosenPayer) }
    }

    @ViewBuilder private var invoicePicker: some View {
        let others = (waitingInvoices + health.statuses).reduce(into: [HealthInvoiceStatus]()) { list, status in
            if !list.contains(where: { $0.id == status.id }) && !selected.contains(status.id) { list.append(status) }
        }
        let waitingIDs = Set(waitingInvoices.map(\.id))
        Menu(selected.isEmpty ? "Rechnung wählen" : "Weitere Rechnung") {
            ForEach(others) { status in
                Button("\(status.invoice.practice) · \(HealthText.day(status.invoice.invoiceDay))\(waitingIDs.contains(status.id) ? " · eingereicht" : "")") {
                    selected.append(status.id)
                    if editing != nil { included?.formUnion(status.positions.map(\.position.id)) }
                }
            }
        }
        .disabled(others.isEmpty)
    }

    private func invoiceBlock(_ status: HealthInvoiceStatus) -> some View {
        Section {
            ForEach(status.positions, id: \.position.id) { line in
                if isIncluded(line.position.id) {
                    positionRow(line)
                } else {
                    Button("\(line.position.text) · nicht im Bescheid, aufnehmen", systemImage: "plus.circle") {
                        included?.insert(line.position.id)
                    }
                    .buttonStyle(.link)
                }
            }
        } header: {
            HStack {
                Text("\(status.invoice.practice) · \(HealthText.day(status.invoice.invoiceDay))")
                Spacer()
                Button("Alles wie erwartet") { fillExpected(status) }.controlSize(.small)
                Button("Rechnung entfernen", systemImage: "minus.circle") { removeInvoice(status) }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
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
                VStack(alignment: .leading, spacing: 1) {
                    Text([line.position.code, line.position.text].compactMap { $0 }.joined(separator: " · "))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("erwartet \(HealthText.money(expected))").font(.callout).foregroundStyle(Palette.muted).monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                TextField("Betrag", text: Binding(get: { text }, set: { amounts[id] = $0 }))
                    .labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).monospacedDigit()
                    .foregroundStyle(value == nil || differs ? Palette.orange : .primary)
                    .frame(width: 96)
                if editing == nil, included != nil {
                    Button {
                        excludePosition(id)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Aus dem Bescheid nehmen: \(line.position.text)")
                }
            }
            if differs {
                TextField("Grund laut Bescheid", text: Binding(get: { reasons[id] ?? "" }, set: { reasons[id] = $0 }), prompt: Text("Grund laut Bescheid"))
                    .labelsHidden().textFieldStyle(.roundedBorder)
            }
        }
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
        do { try health.saveDecision(decision, basedOn: editing); dismiss() } catch { validation = error.localizedDescription }
    }
}
