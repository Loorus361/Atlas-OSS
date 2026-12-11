import SwiftUI
import UniformTypeIdentifiers

/// Rechnung am Mac erfassen oder bearbeiten, wie am iPhone (DHealthInvoiceSheet): PDF oder Bild befüllt die Felder vor,
/// die Summe der Positionen wird gegen den Betrag laut Beleg geprüft, ohne Positionen genügt der Rechnungsbetrag.
/// Die GOÄ-Ziffer bringt Leistung, üblichen Faktor und Betrag mit, „Zahlbar bis“ schlägt einen Monat vor.
struct HealthInvoiceForm: View {
    let editing: HealthInvoice?
    @Environment(HealthModel.self) private var health
    @Environment(\.dismiss) private var dismiss

    @State private var practice = ""
    @State private var number = ""
    @State private var invoiceDay = Date.now
    @State private var hasTreatmentDay = false
    @State private var treatmentDay = Date.now
    @State private var hasDueDay = false
    @State private var dueDay = Date.now
    @State private var paid = false
    @State private var paidDay = Date.now
    @State private var positions: [HealthPositionDraft] = []
    @State private var totalText = ""
    @State private var held = false
    @State private var neutral = false
    @State private var note = ""
    @State private var validation: String?
    @State private var importing = false
    @State private var readTask: Task<Void, Never>?
    private var reading: Bool { readTask != nil }
    @State private var scanNote: String?
    /// Stand beim Öffnen; Grundlage für die Konfliktprüfung beim Sichern.
    @State private var original: HealthInvoice?

    private var total: Decimal? { HealthText.parseMoney(totalText) }
    private var positionSum: Decimal { positions.compactMap { HealthText.parseMoney($0.amount) }.reduce(0, +) }
    private var mismatch: Bool { !positions.isEmpty && total != nil && total != positionSum }
    private var canSave: Bool {
        !practice.trimmingCharacters(in: .whitespaces).isEmpty && !positions.contains { !$0.isValid } && !mismatch
            && (!positions.isEmpty || (total ?? 0) > 0) && health.store != nil && !reading
    }

    var body: some View {
        FormSheet(title: editing == nil ? "Rechnung erfassen" : "Rechnung bearbeiten", subtitle: editing?.practice,
                  width: 700, height: 720, validation: validation, primaryTitle: "Sichern", primaryDisabled: !canSave,
                  primary: save) {
            Section {
                HStack {
                    Button(reading ? "Beleg wird gelesen …" : "PDF oder Bild einlesen", systemImage: "doc.viewfinder") { importing = true }
                        .disabled(reading)
                    if reading { ProgressView().controlSize(.small) }
                }
            } footer: {
                if let scanNote { Text(scanNote).foregroundStyle(Palette.muted) }
            }
            Section {
                TextField("Praxis", text: $practice, prompt: Text("z. B. Dr. Beispiel"))
                if !suggestions.isEmpty {
                    LabeledContent("Bekannte Praxen") {
                        HStack(spacing: 6) {
                            ForEach(suggestions, id: \.self) { name in
                                Button(name) { practice = name }.controlSize(.small)
                            }
                        }
                    }
                }
                TextField("Rechnungsnummer", text: $number, prompt: Text("Optional"))
            }
            Section {
                dateRow("Rechnungsdatum", date: invoiceDayFollowedByDueDay)
                optionalDateRow("Behandlungsdatum", on: $hasTreatmentDay, date: $treatmentDay)
                optionalDateRow("Zahlbar bis", on: dueDaySwitch, date: $dueDay)
                optionalDateRow("Bezahlt", on: $paid, date: $paidDay)
            }
            Section {
                if !positions.isEmpty { HealthPositionHeader() }
                ForEach($positions) { $position in
                    HealthPositionRow(position: $position) {
                        let id = position.id
                        positions.removeAll { $0.id == id }
                    }
                }
                Button("Position hinzufügen", systemImage: "plus") { positions.append(HealthPositionDraft()) }
            } header: {
                Text("Positionen")
            } footer: {
                Text(positions.isEmpty ? "Ohne Positionen wird der Rechnungsbetrag als eine Position gespeichert."
                                       : "GOÄ-Ziffer und Faktor sind optional (z. B. Apotheke).")
                    .foregroundStyle(Palette.muted)
            }
            Section {
                TextField("Rechnungsbetrag", text: $totalText, prompt: Text("laut Beleg")).monospacedDigit()
                if !positions.isEmpty {
                    LabeledContent("Summe der Positionen") { Text(HealthText.money(positionSum)).monospacedDigit() }
                }
            } footer: {
                if mismatch, let total {
                    Text("Summe weicht um \(HealthText.money(positionSum - total)) vom Rechnungsbetrag ab. Bitte Positionen prüfen.")
                        .foregroundStyle(Palette.orange)
                } else if !totalText.isEmpty && total == nil {
                    Text("Betrag in Euro, z. B. 26,80.").foregroundStyle(Palette.orange)
                }
            }
            Section {
                Toggle(isOn: $held) {
                    Text("Bei Barmenia zurückhalten")
                    Text("Für die Beitragsrückerstattung")
                }
                Toggle(isOn: $neutral) {
                    Text("Schadet der Rückerstattung nicht")
                    Text("Vorsorge, Schutzimpfung, Zahnprophylaxe")
                }
                TextField("Notiz", text: $note, prompt: Text("Optional"), axis: .vertical).lineLimit(1...4)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let error): validation = error.localizedDescription
            }
        }
        .onAppear(perform: load)
        .onDisappear { readTask?.cancel() }
    }

    /// Einschalten schlägt einen Monat nach dem Rechnungsdatum vor. Eigene Bindungen statt `onChange`, damit Laden und
    /// Einlesen eines Belegs nichts überschreiben.
    private var dueDaySwitch: Binding<Bool> {
        Binding(get: { hasDueDay }, set: { on in
            if on { dueDay = HealthDay.oneMonth(after: invoiceDay) }
            hasDueDay = on
        })
    }
    /// „Zahlbar bis“ folgt dem Rechnungsdatum, solange es dem Vorschlag entspricht.
    private var invoiceDayFollowedByDueDay: Binding<Date> {
        Binding(get: { invoiceDay }, set: { new in
            if hasDueDay, HealthDay.string(dueDay) == HealthDay.string(HealthDay.oneMonth(after: invoiceDay)) {
                dueDay = HealthDay.oneMonth(after: new)
            }
            invoiceDay = new
        })
    }

    private var suggestions: [String] {
        let query = practice.trimmingCharacters(in: .whitespaces).lowercased()
        return Array(health.practices.filter { query.isEmpty || ($0.lowercased().contains(query) && $0.lowercased() != query) }.prefix(4))
    }

    private func dateRow(_ label: String, date: Binding<Date>) -> some View {
        DatePicker(label, selection: date, displayedComponents: .date)
            .environment(\.timeZone, HealthDay.calendar.timeZone)
    }

    @ViewBuilder private func optionalDateRow(_ label: String, on: Binding<Bool>, date: Binding<Date>) -> some View {
        Toggle(label, isOn: on)
        if on.wrappedValue { dateRow("\(label): Tag", date: date) }
    }

    private func day(_ key: String) -> Date? { try? HealthDay.date(key) }

    private func load() {
        guard let editing, original == nil else { return }
        original = editing
        practice = editing.practice; number = editing.number ?? ""
        invoiceDay = day(editing.invoiceDay) ?? .now
        if let d = editing.treatmentDay.flatMap(day) { hasTreatmentDay = true; treatmentDay = d }
        if let d = editing.dueDay.flatMap(day) { hasDueDay = true; dueDay = d }
        if let d = editing.paidDay.flatMap(day) { paid = true; paidDay = d }
        positions = editing.positions.map(HealthPositionDraft.init)
        totalText = HealthText.moneyInput(editing.total)
        held = editing.insurerHeld; neutral = editing.bonusNeutral; note = editing.note ?? ""
    }

    private func read(_ url: URL) {
        guard !reading else { return }
        scanNote = nil
        validation = nil
        readTask = Task {
            defer { readTask = nil }
            do {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let isPDF = UTType(filenameExtension: url.pathExtension)?.conforms(to: .pdf) == true
                let lines = isPDF ? try await HealthTextReader.lines(fromPDF: url) : try await HealthTextReader.lines(fromImage: url)
                try Task.checkCancellation()
                apply(HealthInvoiceParser.parse(lines: lines))
            } catch {
                if !Task.isCancelled { validation = error.localizedDescription }
            }
        }
    }

    private func apply(_ draft: HealthInvoiceDraft) {
        if let value = draft.practice {
            // Bekannte Praxis bevorzugen, damit dieselbe Praxis nicht in zwei Schreibweisen entsteht.
            practice = health.practices.first { $0.lowercased() == value.lowercased() } ?? value
        }
        if let value = draft.number { number = value }
        if let d = draft.invoiceDay.flatMap(day) { invoiceDay = d }
        if let d = draft.treatmentDay.flatMap(day) { hasTreatmentDay = true; treatmentDay = d }
        if let d = draft.dueDay.flatMap(day) { hasDueDay = true; dueDay = d }
        if !draft.positions.isEmpty { positions = draft.positions.map(HealthPositionDraft.init) }
        if let value = draft.total { totalText = HealthText.moneyInput(value) }
        let found = draft.positions.count
        scanNote = found == 0 && draft.total == nil
            ? "Keine Beträge erkannt. Bitte von Hand eintragen."
            : "Aus dem Beleg vorbefüllt: \(found == 1 ? "1 Position" : "\(found) Positionen"). Bitte prüfen."
    }

    private func save() {
        guard canSave else { return }
        var list = positions.compactMap { $0.position }
        if list.isEmpty, let total, total > 0 { list = [HealthPosition(text: "Rechnung", amount: total)] }
        let key = HealthDay.string
        var invoice = original ?? HealthInvoice(practice: "", invoiceDay: key(invoiceDay), positions: [])
        invoice.practice = practice.trimmingCharacters(in: .whitespacesAndNewlines)
        invoice.invoiceDay = key(invoiceDay)
        invoice.treatmentDay = hasTreatmentDay ? key(treatmentDay) : nil
        invoice.number = number
        invoice.dueDay = hasDueDay ? key(dueDay) : nil
        invoice.paidDay = paid ? key(paidDay) : nil
        invoice.positions = list
        invoice.insurerHeld = held; invoice.bonusNeutral = neutral; invoice.note = note
        do { try health.saveInvoice(invoice, basedOn: original); dismiss() }
        catch { validation = error.localizedDescription }
    }
}

/// Spaltentitel über den Positionen; ausgefüllte Felder zeigen ihren Platzhalter nicht mehr.
private struct HealthPositionHeader: View {
    static let codeWidth: CGFloat = 64, factorWidth: CGFloat = 82, amountWidth: CGFloat = 84

    var body: some View {
        HStack(spacing: 8) {
            Text("GOÄ").frame(width: Self.codeWidth, alignment: .leading)
            Text("Leistung").frame(maxWidth: .infinity, alignment: .leading)
            Text("Faktor").frame(width: Self.factorWidth, alignment: .leading)
            Text("Betrag €").frame(width: Self.amountWidth, alignment: .leading)
            Color.clear.frame(width: 20, height: 1)
        }
        .font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
    }
}

/// Eine Position in einer Zeile: Ziffer, Leistung, Faktor, Betrag.
private struct HealthPositionRow: View {
    @Binding var position: HealthPositionDraft
    let remove: () -> Void

    private static var catalog: GoaeCatalog? { try? GoaeCatalog.bundled.get() }

    /// Eigene Bindungen statt `onChange`: Nur Eingaben von Hand übernehmen Vorschläge aus dem Katalog.
    private var code: Binding<String> {
        Binding(get: { position.code }, set: { position.setCode($0, catalog: Self.catalog) })
    }
    private var factor: Binding<String> {
        Binding(get: { position.factor }, set: { position.setFactor($0, catalog: Self.catalog) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                TextField("GOÄ", text: code, prompt: Text("—")).frame(width: HealthPositionHeader.codeWidth)
                TextField("Leistung", text: $position.text, prompt: Text("Leistung"))
                HStack(spacing: 2) {
                    TextField("Faktor", text: factor, prompt: Text("—")).monospacedDigit()
                    Stepper("Faktor ändern", onIncrement: { position.stepFactor(up: true, catalog: Self.catalog) },
                            onDecrement: { position.stepFactor(up: false, catalog: Self.catalog) })
                }
                .frame(width: HealthPositionHeader.factorWidth)
                TextField("Betrag", text: $position.amount, prompt: Text("0,00")).frame(width: HealthPositionHeader.amountWidth).monospacedDigit()
                    .foregroundStyle(HealthText.parseMoney(position.amount) == nil && !position.amount.isEmpty ? Palette.orange : .primary)
                Button("Position entfernen", systemImage: "minus.circle", action: remove)
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            .labelsHidden().textFieldStyle(.roundedBorder)
            if let factor = HealthText.parseFactor(position.factor), factor > Decimal(string: "3.5")! {
                Text("Über 3,5-fach: Die Beihilfe kürzt voraussichtlich, die Ergänzung übernimmt den Rest.")
                    .font(.callout).foregroundStyle(Palette.muted)
            }
        }
    }
}
