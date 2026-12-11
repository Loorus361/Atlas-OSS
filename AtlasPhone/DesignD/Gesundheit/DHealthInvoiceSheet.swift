import SwiftUI
import VisionKit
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
    @State private var positions: [HealthPositionDraft] = []
    @State private var totalText = ""
    @State private var held = false
    @State private var neutral = false
    @State private var note = ""
    @State private var loaded = false
    @State private var error: String?
    @State private var choosingSource = false
    @State private var showsCamera = false
    @State private var cameraResult: Result<VNDocumentCameraScan?, Error>?
    @State private var scanError: String?
    @State private var importing = false
    @State private var readTask: Task<Void, Never>?
    private var reading: Bool { readTask != nil }
    @State private var scanNote: String?

    private var total: Decimal? { HealthText.parseMoney(totalText) }
    private var positionSum: Decimal { positions.compactMap { HealthText.parseMoney($0.amount) }.reduce(0, +) }
    private var invalidPosition: Bool { positions.contains { !$0.isValid } }
    private var mismatch: Bool { !positions.isEmpty && total != nil && total != positionSum }
    private var canSave: Bool {
        !practice.trimmingCharacters(in: .whitespaces).isEmpty && !invalidPosition && !mismatch
            && (!positions.isEmpty || (total ?? 0) > 0) && health.store != nil && !reading
    }

    var body: some View {
        PaperSheet(kicker: "Gesundheit · Rechnung", title: editing == nil ? "Rechnung erfassen" : "Rechnung bearbeiten",
                   closeLabel: "Abbrechen") {
            scanBar
            if let scanError { PaperFootnote(scanError, warning: true) }
            else if let scanNote { PaperFootnote(scanNote) }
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
        .fullScreenCover(isPresented: $showsCamera, onDismiss: finishCamera) {
            HealthDocumentCamera { result in
                cameraResult = result
                showsCamera = false
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
            guard case .success(let url) = result else {
                if case .failure(let failure) = result { scanError = failure.localizedDescription }
                return
            }
            read {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if UTType(filenameExtension: url.pathExtension)?.conforms(to: .pdf) == true {
                    return try await HealthTextReader.scan(fromPDF: url)
                }
                return try await HealthTextReader.scan(fromImage: url)
            }
        }
        .onAppear(perform: load)
        .onDisappear { readTask?.cancel() }
        .saveErrorAlert($error)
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
            PaperFieldRow("Rechnungsdatum") { DatePicker("Rechnungsdatum", selection: invoiceDayFollowedByDueDay, displayedComponents: .date).labelsHidden() }
            PaperDivider().padding(.leading, 16)
            optionalDate("Behandlungsdatum", on: $hasTreatmentDay, date: $treatmentDay)
            PaperDivider().padding(.leading, 16)
            optionalDate("Zahlbar bis", on: dueDaySwitch, date: $dueDay)
            PaperDivider().padding(.leading, 16)
            optionalDate("Bezahlt", on: $paid, date: $paidDay)
        }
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
                withAnimation(.snappy) { positions.append(HealthPositionDraft()) }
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
            positions = editing.positions.map(HealthPositionDraft.init)
            totalText = HealthText.moneyInput(editing.total)
            held = editing.insurerHeld; neutral = editing.bonusNeutral; note = editing.note ?? ""
        } else if scan {
            choosingSource = true
        }
    }

    private func day(_ key: String) -> Date? { try? HealthDay.date(key) }

    private func finishCamera() {
        guard let result = cameraResult else { return }
        cameraResult = nil
        switch result {
        case .success(let scan?):
            read {
                try await HealthTextReader.scan(pageCount: scan.pageCount) { scan.imageOfPage(at: $0).cgImage }
            }
        case .success(nil): break
        case .failure(let failure): scanError = failure.localizedDescription
        }
    }

    private func read(_ operation: @escaping @MainActor () async throws -> HealthTextReader.Scan) {
        guard !reading else { return }
        scanError = nil
        readTask = Task {
            defer { readTask = nil }
            do {
                let result = try await operation()
                try Task.checkCancellation()
                apply(result)
            } catch {
                if !Task.isCancelled { scanError = error.localizedDescription }
            }
        }
    }

    private func apply(_ result: HealthTextReader.Scan) {
        let draft = HealthInvoiceParser.parse(lines: result.lines)
        withAnimation(.snappy) {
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
        }
        scanNote = result.note(for: draft)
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

/// Eine Position: Leistung oben, darunter Ziffer, Faktor und Betrag.
struct DPositionEditor: View {
    @Binding var position: HealthPositionDraft
    let remove: () -> Void
    @State private var choosingFactor = false

    private static var catalog: GoaeCatalog? { try? GoaeCatalog.bundled.get() }

    /// Eigene Bindung statt `onChange`: Nur Eingaben von Hand übernehmen Vorschläge aus dem Katalog.
    private var code: Binding<String> {
        Binding(get: { position.code }, set: { position.setCode($0, catalog: Self.catalog) })
    }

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
            HStack(alignment: .top, spacing: 12) {
                labeled("GOÄ", TextField("—", text: code).keyboardType(.numbersAndPunctuation))
                labeled("Faktor", factorButton)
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

    private var factorButton: some View {
        Button {
            // Sonst deckt die Tastatur das Formular neben dem Rad zu.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            choosingFactor = true
        } label: {
            Text(position.factor.isEmpty ? "—" : position.factor)
                .foregroundStyle(position.factor.isEmpty ? Paper.secondary : Paper.ink)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Faktor \(position.factor.isEmpty ? "nicht gesetzt" : position.factor)")
        .popover(isPresented: $choosingFactor) {
            DFactorWheel(factor: Binding(get: { position.factor },
                                         set: { position.setFactor($0, catalog: Self.catalog) }),
                         usual: Self.catalog?.entry(code: position.code).map { HealthText.factorInput($0.rate.regularFactor) } ?? "1,0")
                .presentationCompactAdaptation(.popover)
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

/// Faktor wählen: Rad von 1,0 bis 10,0; höhere oder krumme Werte von Hand, „Ohne“ für Positionen ohne Faktor.
private struct DFactorWheel: View {
    @Binding var factor: String
    let usual: String

    var body: some View {
        let shown = factor.isEmpty ? usual : (HealthText.parseFactor(factor).map(HealthText.factorInput) ?? usual)
        VStack(spacing: 8) {
            Picker("Faktor", selection: Binding(get: { shown }, set: { factor = $0 })) {
                ForEach(HealthPositionDraft.factorChoices(including: shown), id: \.self) { Text($0).monospacedDigit() }
            }
            .pickerStyle(.wheel).frame(width: 180, height: 150)
            HStack {
                TextField("Anderer Wert", text: $factor).keyboardType(.decimalPad).monospacedDigit()
                    .textFieldStyle(.roundedBorder)
                Button("Ohne") { factor = "" }
            }
            .padding(.horizontal, 12).padding(.bottom, 10)
        }
        .frame(width: 200)
    }
}
