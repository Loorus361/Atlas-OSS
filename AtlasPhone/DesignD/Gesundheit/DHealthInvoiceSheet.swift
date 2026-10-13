import SwiftUI
import UniformTypeIdentifiers

/// Rechnung erfassen oder bearbeiten (#82). Scannen (Kamera oder PDF/Bild) befüllt die Felder vor; alles bleibt
/// korrigierbar. Ohne Positionen genügt der Rechnungsbetrag (eine Position „Rechnung“). Die Summe der Positionen wird
/// gegen den Betrag laut Beleg geprüft. Kein Feld „für wen“ (jeweils eine Person), kein Bemessungssatz (fest 50/50).
struct DHealthInvoiceSheet: View {
    let editing: HealthInvoice?
    let scan: Bool
    @Environment(HealthModel.self) private var health
    @Environment(\.dismiss) private var dismiss

    @State private var practice = ""
    @State private var invoiceDay = Date.now
    @State private var hasTreatmentDay = false
    @State private var treatmentDay = Date.now
    @State private var number = ""
    @State private var hasDueDay = false
    @State private var dueDay = Date.now
    @State private var paid = false
    @State private var paidDay = Date.now
    @State private var positions: [DPositionDraft] = []
    @State private var totalText = ""
    @State private var held = false
    @State private var neutral = false
    @State private var note = ""
    @State private var loaded = false
    @State private var error: String?
    @State private var choosingSource = false
    @State private var showsCamera = false
    @State private var importing = false
    @State private var reading = false
    @State private var scanNote: String?

    private var total: Decimal? { HealthText.parseMoney(totalText) }
    private var positionSum: Decimal { positions.compactMap { HealthText.parseMoney($0.amount) }.reduce(0, +) }
    private var invalidPosition: Bool { positions.contains { !$0.isValid } }
    private var mismatch: Bool { !positions.isEmpty && total != nil && total != positionSum }
    private var canSave: Bool {
        !practice.trimmingCharacters(in: .whitespaces).isEmpty && !invalidPosition && !mismatch
            && (!positions.isEmpty || (total ?? 0) > 0) && health.store != nil
    }

    var body: some View {
        PaperSheet(kicker: "Gesundheit · Rechnung", title: editing == nil ? "Rechnung erfassen" : "Rechnung bearbeiten",
                   closeLabel: "Abbrechen") {
            scanBar
            if let scanNote { PaperFootnote(scanNote) }
            practiceGroup
            datesGroup
            positionsGroup
            totalGroup
            optionsGroup
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: !canSave) { save() }
        }
        .presentationDetents([.large])
        .environment(\.timeZone, HealthDay.calendar.timeZone)
        .confirmationDialog("Beleg einlesen", isPresented: $choosingSource, titleVisibility: .visible) {
            if HealthDocumentCamera.isAvailable { Button("Kamera") { showsCamera = true } }
            Button("PDF oder Bild aus Dateien") { importing = true }
        }
        .fullScreenCover(isPresented: $showsCamera) {
            HealthDocumentCamera { images in
                showsCamera = false
                guard !images.isEmpty else { return }
                read { try await HealthTextReader.lines(from: images) }
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
            guard case .success(let url) = result else { return }
            read {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if UTType(filenameExtension: url.pathExtension)?.conforms(to: .pdf) == true {
                    return try await HealthTextReader.lines(fromPDF: url)
                }
                guard let image = UIImage(contentsOfFile: url.path)?.cgImage else {
                    throw HealthError.invalid("Das Bild lässt sich nicht öffnen.")
                }
                return try await HealthTextReader.lines(from: [image])
            }
        }
        .onAppear(perform: load)
        .privateAlert($error)
    }

    // MARK: Abschnitte

    @ViewBuilder private var scanBar: some View {
        Button { choosingSource = true } label: {
            HStack(spacing: 10) {
                if reading { ProgressView() } else { Image(systemName: "doc.viewfinder").font(.title3) }
                Text(reading ? "Beleg wird gelesen …" : "Beleg scannen oder PDF wählen").font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(PaperArea.gesundheit.dark)
            .padding(.horizontal, 16).frame(minHeight: 52)
            .background(PaperArea.gesundheit.light, in: .rect(cornerRadius: 22))
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .disabled(reading)
    }

    private var practiceGroup: some View {
        let query = practice.trimmingCharacters(in: .whitespaces).lowercased()
        let suggestions = health.practices.filter { query.isEmpty || ($0.lowercased().contains(query) && $0.lowercased() != query) }.prefix(6)
        return VStack(alignment: .leading, spacing: 8) {
            PaperGroup {
                field("Praxis", "z. B. Dr. Beispiel", text: $practice)
                PaperDivider().padding(.leading, 16)
                field("Rechnungsnummer", "optional", text: $number)
            }
            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(suggestions), id: \.self) { name in
                            PaperChip(title: name) { practice = name }
                        }
                    }
                }
                .scrollClipDisabled()
            }
        }
    }

    private var datesGroup: some View {
        PaperGroup {
            PaperFieldRow("Rechnungsdatum") { DatePicker("Rechnungsdatum", selection: $invoiceDay, displayedComponents: .date).labelsHidden() }
            PaperDivider().padding(.leading, 16)
            optionalDate("Behandlungsdatum", on: $hasTreatmentDay, date: $treatmentDay)
            PaperDivider().padding(.leading, 16)
            optionalDate("Zahlbar bis", on: $hasDueDay, date: $dueDay)
            PaperDivider().padding(.leading, 16)
            optionalDate("Bezahlt", on: $paid, date: $paidDay)
        }
    }

    private func optionalDate(_ label: String, on: Binding<Bool>, date: Binding<Date>) -> some View {
        PaperFieldRow(label) {
            HStack(spacing: 8) {
                if on.wrappedValue { DatePicker(label, selection: date, displayedComponents: .date).labelsHidden() }
                Toggle(label, isOn: on.animation(.snappy)).labelsHidden().tint(Paper.running)
            }
        }
    }

    private var positionsGroup: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Positionen").font(.headline)
            ForEach($positions) { $position in
                DPositionEditor(position: $position) { positions.removeAll { $0.id == position.id } }
            }
            Button {
                withAnimation(.snappy) { positions.append(DPositionDraft()) }
            } label: {
                Label("Position hinzufügen", systemImage: "plus").foregroundStyle(Paper.secondary)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).padding(.horizontal, 16)
                    .background(Paper.card, in: .rect(cornerRadius: 22)).contentShape(.rect)
            }
            .buttonStyle(.plain)
            PaperFootnote(positions.isEmpty ? "Ohne Positionen wird der Rechnungsbetrag als eine Position gespeichert."
                                            : "GOÄ-Ziffer und Faktor sind optional (z. B. Apotheke).")
        }
    }

    private var totalGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            PaperGroup {
                PaperFieldRow("Rechnungsbetrag") {
                    TextField("laut Beleg", text: $totalText).keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing).monospacedDigit().frame(maxWidth: 160)
                }
                if !positions.isEmpty {
                    PaperDivider().padding(.leading, 16)
                    PaperFieldRow("Summe der Positionen") { PaperValueText(text: HealthText.money(positionSum)) }
                }
            }
            if mismatch, let total {
                PaperFootnote("Summe weicht um \(HealthText.money(positionSum - total)) vom Rechnungsbetrag ab. Bitte Positionen prüfen.",
                              warning: true)
            } else if !totalText.isEmpty && total == nil {
                PaperFootnote("Betrag in Euro, z. B. 26,80.", warning: true)
            }
        }
    }

    private var optionsGroup: some View {
        PaperGroup {
            Toggle(isOn: $held) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bei Barmenia zurückhalten")
                    Text("Für die Beitragsrückerstattung").font(.footnote).foregroundStyle(Paper.secondary)
                }
            }
            .tint(Paper.running).padding(.horizontal, 16).frame(minHeight: 60)
            PaperDivider().padding(.leading, 16)
            Toggle(isOn: $neutral) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Schadet der Rückerstattung nicht")
                    Text("Vorsorge, Schutzimpfung, Zahnprophylaxe").font(.footnote).foregroundStyle(Paper.secondary)
                }
            }
            .tint(Paper.running).padding(.horizontal, 16).frame(minHeight: 60)
            PaperDivider().padding(.leading, 16)
            TextField("Notiz", text: $note, axis: .vertical).lineLimit(1...6)
                .padding(.horizontal, 16).padding(.vertical, 14).frame(minHeight: 52, alignment: .leading)
        }
    }

    private func field(_ label: String, _ prompt: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(Paper.secondary)
            TextField(label, text: text, prompt: Text(prompt))
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(minHeight: 60, alignment: .leading)
    }

    // MARK: Laden, Scannen, Sichern

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let editing {
            practice = editing.practice; number = editing.number ?? ""
            invoiceDay = day(editing.invoiceDay) ?? .now
            if let d = editing.treatmentDay.flatMap(day) { hasTreatmentDay = true; treatmentDay = d }
            if let d = editing.dueDay.flatMap(day) { hasDueDay = true; dueDay = d }
            if let d = editing.paidDay.flatMap(day) { paid = true; paidDay = d }
            positions = editing.positions.map(DPositionDraft.init)
            totalText = HealthText.moneyInput(editing.total)
            held = editing.insurerHeld; neutral = editing.bonusNeutral; note = editing.note ?? ""
        } else if scan {
            choosingSource = true
        }
    }

    private func day(_ key: String) -> Date? { try? HealthDay.date(key) }

    private func read(_ operation: @escaping @Sendable () async throws -> [String]) {
        reading = true
        Task {
            do {
                let lines = try await operation()
                apply(HealthInvoiceParser.parse(lines: lines))
            } catch { self.error = error.localizedDescription }
            reading = false
        }
    }

    private func apply(_ draft: HealthInvoiceDraft) {
        withAnimation(.snappy) {
            if let value = draft.practice {
                // Bekannte Praxis bevorzugen, damit dieselbe Praxis nicht in zwei Schreibweisen entsteht.
                practice = health.practices.first { $0.lowercased() == value.lowercased() } ?? value
            }
            if let value = draft.number { number = value }
            if let d = draft.invoiceDay.flatMap(day) { invoiceDay = d }
            if let d = draft.treatmentDay.flatMap(day) { hasTreatmentDay = true; treatmentDay = d }
            if let d = draft.dueDay.flatMap(day) { hasDueDay = true; dueDay = d }
            if !draft.positions.isEmpty { positions = draft.positions.map(DPositionDraft.init) }
            if let value = draft.total { totalText = HealthText.moneyInput(value) }
        }
        let found = draft.positions.count
        scanNote = found == 0 && draft.total == nil
            ? "Keine Beträge erkannt. Bitte von Hand eintragen."
            : "Aus dem Beleg vorbefüllt: \(found == 1 ? "1 Position" : "\(found) Positionen"). Bitte prüfen."
    }

    private func save() {
        var list = positions.compactMap { $0.position }
        if list.isEmpty, let total, total > 0 { list = [HealthPosition(text: "Rechnung", amount: total)] }
        let key = HealthDay.string
        var invoice = editing ?? HealthInvoice(practice: "", invoiceDay: key(invoiceDay), positions: [])
        invoice.practice = practice.trimmingCharacters(in: .whitespacesAndNewlines)
        invoice.invoiceDay = key(invoiceDay)
        invoice.treatmentDay = hasTreatmentDay ? key(treatmentDay) : nil
        invoice.number = number
        invoice.dueDay = hasDueDay ? key(dueDay) : nil
        invoice.paidDay = paid ? key(paidDay) : nil
        invoice.positions = list
        invoice.insurerHeld = held; invoice.bonusNeutral = neutral; invoice.note = note
        do { try health.saveInvoice(invoice, basedOn: editing); dismiss() } catch { self.error = error.localizedDescription }
    }
}

/// Bearbeitbare Position (Texte bis zum Sichern).
struct DPositionDraft: Identifiable, Equatable {
    var id = UUID()
    var code = ""
    var text = ""
    var factor = ""
    var amount = ""
    var day: String?

    init() {}
    init(_ p: HealthPosition) {
        id = p.id; code = p.code ?? ""; text = p.text; factor = p.factor.map(HealthText.factorInput) ?? ""
        amount = HealthText.moneyInput(p.amount); day = p.day
    }
    var isValid: Bool {
        !text.trimmingCharacters(in: .whitespaces).isEmpty && HealthText.parseMoney(amount) != nil
            && (factor.isEmpty || HealthText.parseFactor(factor) != nil)
    }
    var position: HealthPosition? {
        guard isValid, let value = HealthText.parseMoney(amount) else { return nil }
        let cleanCode = code.trimmingCharacters(in: .whitespaces)
        return HealthPosition(id: id, code: cleanCode.isEmpty ? nil : cleanCode, text: text.trimmingCharacters(in: .whitespaces),
                              factor: factor.isEmpty ? nil : HealthText.parseFactor(factor), amount: value, day: day)
    }
}

/// Eine Position: Leistung oben, darunter Ziffer, Faktor und Betrag.
struct DPositionEditor: View {
    @Binding var position: DPositionDraft
    let remove: () -> Void

    var body: some View {
        PaperGroup {
            HStack(spacing: 8) {
                TextField("Leistung", text: $position.text, axis: .vertical).lineLimit(1...3)
                Button(action: remove) {
                    Image(systemName: "minus.circle.fill").font(.title3).foregroundStyle(Paper.outline)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Position entfernen")
            }
            .padding(.leading, 16).padding(.trailing, 4).frame(minHeight: 52)
            PaperDivider().padding(.leading, 16)
            HStack(spacing: 12) {
                labeled("GOÄ", TextField("—", text: $position.code).keyboardType(.numbersAndPunctuation))
                labeled("Faktor", TextField("—", text: $position.factor).keyboardType(.decimalPad))
                labeled("Betrag €", TextField("0,00", text: $position.amount).keyboardType(.numbersAndPunctuation)
                    .foregroundStyle(HealthText.parseMoney(position.amount) == nil && !position.amount.isEmpty ? Paper.overdue : Paper.ink))
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            if let factor = HealthText.parseFactor(position.factor), factor > Decimal(string: "3.5")! {
                PaperFootnote("Über 3,5-fach: Die Beihilfe kürzt voraussichtlich, die Ergänzung übernimmt den Rest.")
                    .padding(.horizontal, 10).padding(.bottom, 8)
            }
        }
    }

    private func labeled(_ label: String, _ field: some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(Paper.secondary)
            field.monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
