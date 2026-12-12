#if !SWIFT_PACKAGE
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import VisionKit
#endif

#if ATLAS_PCC
struct HealthCloudSetting: View {
    @AppStorage(DocumentIntelligence.preference) private var enabled = false

    var body: some View {
        Section {
            Toggle("Private Cloud Compute nutzen", isOn: $enabled)
        } header: {
            Text("Gesundheit · Belege")
        } footer: {
            Text("Beim Scannen sendet Atlas die Belegbilder und bei Bescheiden die gewählten Rechnungspositionen an Apple Private Cloud Compute. Ist der Schalter aus, trägst du alles von Hand ein.")
        }
    }
}
#endif

/// Gemeinsamer Einstieg für Rechnungen und Bescheide. Während der Auswertung ist das Formular gesperrt,
/// Schließen bricht die Aufgabe ab. Keine Belegdaten im SwiftUI-Zustand nach Abschluss.
struct HealthScanButton: View {
    @Binding var reading: Bool
    var startImmediately = false
    var invoiceCount: Int?
    var replacesInput = false
    let process: @MainActor (HealthDocumentReader.Scan) async throws -> String
    @State private var choosing = false
    @State private var importing = false
    @State private var started = false
    @State private var readTask: Task<Void, Never>?
    @State private var scanError: String?
    @State private var note: String?
    #if os(iOS)
    @State private var showsCamera = false
    @State private var cameraResult: Result<VNDocumentCameraScan?, Error>?
    #endif

    private var title: String {
        if reading { return "PCC liest den Beleg …" }
        if invoiceCount != nil { return "Bescheid mit PCC einlesen" }
        #if os(iOS)
        return "Mit PCC scannen oder PDF wählen"
        #else
        return "PDF oder Bild mit PCC einlesen"
        #endif
    }

    private var explanation: String {
        var lines: [String] = []
        if let invoiceCount {
            lines.append("Abgleich mit \(invoiceCount == 1 ? "einer Rechnung" : "\(invoiceCount) Rechnungen"). Nur zugehörige Rechnungen auswählen.")
        }
        lines.append(invoiceCount == nil ? "Die Belegbilder werden an Apple Private Cloud Compute gesendet."
                     : "Belegbilder und ausgewählte Rechnungspositionen werden an Apple Private Cloud Compute gesendet.")
        if replacesInput { lines.append("Der Scan kann bisherige Eingaben ersetzen.") }
        return lines.joined(separator: " ")
    }

    private func startScan() {
        do {
            try DocumentIntelligence.checkAccess()
            scanError = nil
            choosing = true
        } catch { scanError = error.localizedDescription }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            #if os(iOS)
            Button { startScan() } label: {
                HStack(spacing: 10) {
                    if reading { ProgressView() } else { Image(systemName: "doc.viewfinder").font(.title3) }
                    Text(title).font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .foregroundStyle(PaperArea.gesundheit.dark)
                .padding(.horizontal, 16).frame(minHeight: 52)
                .background(PaperArea.gesundheit.light, in: .rect(cornerRadius: 22))
                .contentShape(.rect(cornerRadius: 22))
            }
            .buttonStyle(.plain)
            .disabled(reading)
            .fullScreenCover(isPresented: $showsCamera, onDismiss: finishCamera) {
                HealthDocumentCamera { result in
                    cameraResult = result
                    showsCamera = false
                }
                .ignoresSafeArea()
            }
            #else
            HStack {
                Button(title, systemImage: "doc.viewfinder") {
                    startScan()
                }
                .disabled(reading)
                if reading { ProgressView().controlSize(.small) }
            }
            #endif
            if reading { Button("Scan abbrechen") { readTask?.cancel() }.buttonStyle(.borderless) }
            if let scanError { Text(scanError).font(.footnote).foregroundStyle(.red) }
            else if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
        }
        .confirmationDialog("Beleg einlesen", isPresented: $choosing, titleVisibility: .visible) {
            #if os(iOS)
            if HealthDocumentCamera.isAvailable { Button("Kamera") { showsCamera = true } }
            #endif
            Button("PDF oder Bild aus Dateien") { importing = true }
        } message: { Text(explanation) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
            guard case .success(let url) = result else {
                if case .failure(let failure) = result { scanError = failure.localizedDescription }
                return
            }
            read {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if UTType(filenameExtension: url.pathExtension)?.conforms(to: .pdf) == true {
                    return try await HealthDocumentReader.scan(fromPDF: url)
                }
                return try await HealthDocumentReader.scan(fromImage: url)
            }
        }
        .onAppear {
            if startImmediately && !started { started = true; startScan() }
        }
        .onDisappear { readTask?.cancel() }
    }

    #if os(iOS)
    private func finishCamera() {
        guard let result = cameraResult else { return }
        cameraResult = nil
        switch result {
        case .success(let scan?):
            read { try await HealthDocumentReader.scan(pageCount: scan.pageCount) { scan.imageOfPage(at: $0).cgImage } }
        case .success(nil): break
        case .failure(let failure): scanError = failure.localizedDescription
        }
    }
    #endif

    private func read(_ operation: @escaping @MainActor () async throws -> HealthDocumentReader.Scan) {
        guard !reading else { return }
        reading = true
        scanError = nil
        note = nil
        readTask = Task {
            defer { reading = false; readTask = nil }
            do {
                let scan = try await operation()
                try Task.checkCancellation()
                note = try await process(scan)
            } catch {
                if !Task.isCancelled { scanError = error.localizedDescription }
            }
        }
    }
}

/// Abweichende Behandlungstage aus dem Beleg müssen ebenfalls vor dem Sichern prüfbar sein.
struct HealthPositionDay: View {
    @Binding var day: String?

    var body: some View {
        if let day, let date = try? HealthDay.date(day) {
            HStack {
                DatePicker("Behandlungstag", selection: Binding(get: { date }, set: { self.day = HealthDay.string($0) }),
                           displayedComponents: .date)
                    .environment(\.timeZone, HealthDay.calendar.timeZone)
                Button("Eigenen Behandlungstag entfernen", systemImage: "xmark.circle") { self.day = nil }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
            }
        }
    }
}

/// Die Auswahl kann sich während des Lesens durch den Abgleich ändern. Ergebnisse nur auf dieselbe
/// Rechnungsversion anwenden. Bei einem erfolglosen zweiten Versuch keine Eingaben verwerfen.
struct HealthDecisionScanButton: View {
    @Environment(HealthModel.self) private var health
    let payer: HealthPayer
    let selected: [UUID]
    @Binding var reading: Bool
    @Binding var day: Date
    @Binding var reference: String
    @Binding var forwards: Bool
    @Binding var amounts: [UUID: String]
    @Binding var reasons: [UUID: String]
    @Binding var included: Set<UUID>?

    private var hasInput: Bool {
        !amounts.isEmpty || !reference.isEmpty || included?.isEmpty == false
            || !forwards || HealthDay.string(day) != HealthDay.string(.now)
    }

    var body: some View {
        HealthScanButton(reading: $reading, invoiceCount: selected.count,
                         replacesInput: hasInput, process: apply)
            .id(selected)
    }

    private var context: HealthDecisionScan {
        HealthDecisionScan(payer: payer, invoices: selected.compactMap { health.status($0)?.invoice })
    }

    private func apply(_ scan: HealthDocumentReader.Scan) async throws -> String {
        let before = context
        guard before.invoices.count == selected.count else {
            throw HealthError.invalid("Bitte die Rechnungsauswahl prüfen.")
        }
        let draft = try await before.read(scan)
        try Task.checkCancellation()
        guard before == context else {
            throw HealthError.invalid("Die Rechnungen haben sich geändert. Bitte erneut einlesen.")
        }
        let source = "Apple Private Cloud Compute"
        if draft.amounts.isEmpty && hasInput {
            // Manuelle Beträge behalten. Unbestätigte Standardbeträge sind keine Erstattung.
            if included == nil { included = Set(amounts.keys) }
            return "\(source) · Keine Position zugeordnet. Bisherige Eingaben bleiben erhalten."
        }
        if included != nil {
            day = draft.day ?? .now
            reference = draft.reference ?? ""
            forwards = draft.forwards ?? true
        } else {
            if let value = draft.day { day = value }
            if let value = draft.reference { reference = value }
            if let value = draft.forwards { forwards = value }
        }
        amounts = draft.amounts
        reasons = draft.reasons
        included = Set(amounts.keys)
        let count = before.invoices.reduce(0) { $0 + $1.positions.count }
        return "\(source) · \(amounts.count) von \(count) Positionen zugeordnet. Bitte prüfen und fehlende Positionen bei Bedarf aufnehmen."
    }
}
#endif
