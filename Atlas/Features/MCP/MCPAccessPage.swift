import AppKit
import SwiftUI

private enum MCPLogClientFilter: Hashable {
    case all
    case client(String)
}

/// Einstellungen → KI-Zugriff: Schalter, Verbindungstest, autorisierte Clients und Zugriffsprotokoll (docs/ENTWICKLUNG.md).
struct MCPAccessPage: View {
    private let host = MCPServerHost.shared
    @State private var entries: [MCPAccessEntry] = []
    @State private var failure: String?
    @State private var copiedAddress = false
    @State private var showAddClient = false
    @State private var revokeTarget: MCPClientRecord?
    @State private var showClearLogConfirm = false
    @State private var clientFilter: MCPLogClientFilter = .all

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            serverSurface
            clientsSurface
            logSurface
        }
        .sheet(isPresented: $showAddClient) {
            MCPAddClientSheet(host: host)
        }
        .alert("Zugang widerrufen?", isPresented: Binding(
            get: { revokeTarget != nil },
            set: { if !$0 { revokeTarget = nil } }
        ), presenting: revokeTarget) { client in
            Button("Abbrechen", role: .cancel) {}
            Button("Widerrufen", role: .destructive) {
                do {
                    try host.revokeClient(client.id)
                    failure = nil
                } catch {
                    failure = error.localizedDescription
                }
            }
        } message: { client in
            Text("„\(client.name)“ kann sofort keine Daten mehr aus Atlas abrufen. Der Schlüssel lässt sich nicht wiederherstellen.")
        }
        .alert("Zugriffsprotokoll leeren?", isPresented: $showClearLogConfirm) {
            Button("Abbrechen", role: .cancel) {}
            Button("Leeren", role: .destructive) {
                do {
                    try host.clearLog()
                    entries = []
                    clientFilter = .all
                    failure = nil
                } catch {
                    failure = error.localizedDescription
                }
            }
        } message: {
            Text("Alle gespeicherten Einträge im lokalen Zugriffsprotokoll werden gelöscht.")
        }
        .task {
            let control = host.control
            while !Task.isCancelled {
                let clientsGen = host.clientsGeneration
                let logGen = host.logGeneration
                let loaded = await Task.detached { (control.clients(), control.recentEntries()) }.value
                guard !Task.isCancelled else { break }
                host.applyLoadedClients(loaded.0, generation: clientsGen)
                if logGen == host.logGeneration {
                    entries = loaded.1
                    reconcileClientFilter()
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func reconcileClientFilter() {
        if case .client(let selected) = clientFilter, !availableLogClients.contains(selected) {
            clientFilter = .all
        }
    }

    private var serverSurface: some View {
        Surface {
            VStack(alignment: .leading, spacing: 14) {
                Toggle(isOn: Binding(get: { host.isOn }, set: { host.setEnabled($0) })) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("MCP-Server").font(.title2.weight(.semibold))
                        Text("KI-Programme können Atlas-Daten über ihn nur lesen, nie ändern. Er läuft, solange Atlas geöffnet ist, und ist nur lokal auf diesem Mac erreichbar.")
                            .font(.callout).foregroundStyle(Palette.muted)
                    }
                }
                .toggleStyle(.switch)
                Divider()
                LabeledContent("Status") {
                    Label(statusText, systemImage: "circle.fill").labelStyle(MCPStatusLabelStyle(color: statusColor))
                }
                LabeledContent("Adresse") {
                    HStack(spacing: 8) {
                        Text(host.address).monospaced().textSelection(.enabled)
                        Button(copiedAddress ? "Kopiert" : "Kopieren", systemImage: copiedAddress ? "checkmark" : "doc.on.doc") {
                            copyPlain(host.address)
                            copiedAddress = true
                            Task {
                                try? await Task.sleep(for: .seconds(2))
                                copiedAddress = false
                            }
                        }
                        .buttonStyle(AtlasButtonStyle(compact: true))
                    }
                }
                HStack(spacing: 12) {
                    Button("Verbindung testen", systemImage: "waveform.path.ecg") {
                        host.testConnection()
                    }
                    .buttonStyle(AtlasButtonStyle(compact: true))
                    .disabled(!host.status.isRunning || host.testState == .running)
                    testStatusView
                    Spacer()
                }
                if let failure {
                    Text(failure).font(.callout).foregroundStyle(.red)
                }
            }
        }
    }

    @ViewBuilder
    private var testStatusView: some View {
        switch host.testState {
        case .idle:
            EmptyView()
        case .running:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Prüfe …").font(.callout).foregroundStyle(Palette.muted)
            }
        case .succeeded(let count, let ms):
            Label("Erreichbar · \(count) Werkzeuge · \(ms) ms", systemImage: "checkmark.circle.fill")
                .font(.callout)
                .foregroundStyle(Palette.green)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(Palette.orange)
        }
    }

    private var clientsSurface: some View {
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Autorisierte Clients").font(.title2.weight(.semibold))
                        Text("Jeder Client erhält einen eigenen Schlüssel und lässt sich einzeln pausieren, auf Bereiche begrenzen oder widerrufen.")
                            .font(.callout).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 12)
                    Button("Client hinzufügen", systemImage: "plus") {
                        showAddClient = true
                    }
                    .buttonStyle(AtlasButtonStyle(prominent: true, compact: true))
                }
                if host.clients.isEmpty {
                    Text("Noch keine Clients eingerichtet. Lege einen Zugang für T3 Code, Claude Code oder Codex an.")
                        .font(.callout)
                        .foregroundStyle(Palette.muted)
                        .padding(.vertical, 8)
                } else {
                    Divider()
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(host.clients) { client in
                            MCPClientRow(
                                client: client,
                                onToggle: { enabled in
                                    do { try host.setClientEnabled(client.id, enabled: enabled); failure = nil }
                                    catch { failure = error.localizedDescription }
                                },
                                onUpdated: { name, domains in
                                    do { try host.updateClient(client.id, name: name, allowedDomains: domains); failure = nil }
                                    catch { failure = error.localizedDescription }
                                },
                                onRevoke: { revokeTarget = client }
                            )
                            if client.id != host.clients.last?.id { Divider() }
                        }
                    }
                }
            }
        }
    }

    private var logSurface: some View {
        Surface {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Zugriffsprotokoll").font(.title2.weight(.semibold))
                        Text("Bleibt auf diesem Mac. Festgehalten wird, welcher Client was gefragt hat, nicht die Antworten.")
                            .font(.callout).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 8)
                    if !entries.isEmpty {
                        Picker("Client", selection: $clientFilter) {
                            Text("Alle Clients").tag(MCPLogClientFilter.all)
                            ForEach(availableLogClients, id: \.self) { name in
                                Text(name).tag(MCPLogClientFilter.client(name))
                            }
                        }
                        .labelsHidden()
                        .frame(width: 150)
                        Button("Leeren") { showClearLogConfirm = true }
                            .buttonStyle(AtlasButtonStyle(compact: true))
                    }
                }
                if filteredEntries.isEmpty {
                    Text(entries.isEmpty ? "Noch keine Zugriffe." : "Keine Einträge für diesen Filter.")
                        .foregroundStyle(Palette.muted).padding(.vertical, 8)
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(filteredEntries) { entry in
                            MCPAccessRow(entry: entry)
                            if entry.id != filteredEntries.last?.id { Divider() }
                        }
                    }
                }
            }
        }
    }

    private var availableLogClients: [String] {
        Array(Set(entries.compactMap(\.clientName))).sorted()
    }

    private var filteredEntries: [MCPAccessEntry] {
        switch clientFilter {
        case .all: return entries
        case .client(let name): return entries.filter { $0.clientName == name }
        }
    }

    private var statusText: String {
        let prefix = host.control.isTestInstance ? "Prüfinstanz: " : ""
        return switch host.status {
        case .off: prefix + "Ausgeschaltet"
        case .starting: prefix + "Startet …"
        case .running(let ipv6): prefix + (ipv6 ? "Läuft (IPv4 & IPv6 lokal)" : "Läuft (IPv4 lokal)")
        case .failed(let message): prefix + message
        }
    }

    private var statusColor: Color {
        switch host.status {
        case .off, .starting: Palette.muted
        case .running: Palette.green
        case .failed: Palette.orange
        }
    }

    private func copyPlain(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
    }
}

private struct MCPClientRow: View {
    let client: MCPClientRecord
    let onToggle: (Bool) -> Void
    let onUpdated: (String, Set<Speicher>) -> Void
    let onRevoke: () -> Void
    @State private var showEdit = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(client.name).font(.body.weight(.medium))
                    Text(kindLabel)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Palette.fill, in: .capsule)
                        .foregroundStyle(Palette.muted)
                    if !client.isEnabled {
                        Text("Pausiert")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Palette.orange.opacity(0.15), in: .capsule)
                            .foregroundStyle(Palette.orange)
                    }
                }
                HStack(spacing: 8) {
                    Text(lastUsedText).font(.caption).foregroundStyle(Palette.muted)
                    if let agent = client.lastClientAgent {
                        Text("· \(agent)").font(.caption).foregroundStyle(Palette.muted)
                    }
                }
                Text(domainsSummary).font(.caption).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 8)
            Button("Bearbeiten") { showEdit.toggle() }
                .buttonStyle(AtlasButtonStyle(compact: true))
                .popover(isPresented: $showEdit, arrowEdge: .bottom) {
                    MCPClientEditPopover(name: client.name, allowed: client.allowedDomains, onChange: onUpdated)
                }
            Toggle("Aktiv", isOn: Binding(get: { client.isEnabled }, set: onToggle))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(client.isEnabled ? "Client pausieren" : "Client wieder aktivieren")
            Button(role: .destructive, action: onRevoke) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Client widerrufen")
        }
        .padding(.vertical, 10)
    }

    private var kindLabel: String {
        switch client.authKind {
        case .token: "Schlüssel"
        case .legacy: "Bisherig"
        case .oauth: "OAuth"
        }
    }

    private var lastUsedText: String {
        if let last = client.lastUsedAt {
            return "Zuletzt: \(last.formatted(.relative(presentation: .named)))"
        }
        return "Noch nicht genutzt"
    }

    private var domainsSummary: String {
        let active = Speicher.allCases.filter { client.allowedDomains.contains($0) }.map(\.displayName)
        return active.isEmpty ? "Keine Bereiche freigegeben" : active.joined(separator: " · ")
    }
}

private struct MCPClientEditPopover: View {
    let initialName: String
    @State private var name: String
    @State private var allowed: Set<Speicher>
    let onChange: (String, Set<Speicher>) -> Void

    init(name: String, allowed: Set<Speicher>, onChange: @escaping (String, Set<Speicher>) -> Void) {
        self.initialName = name
        _name = State(initialValue: name)
        _allowed = State(initialValue: allowed)
        self.onChange = onChange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Client bearbeiten").font(.headline)
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit { commitNameIfChanged() }
            Divider()
            Text("Freigegebene Bereiche (nur lesend)").font(.subheadline.weight(.medium))
            ForEach(Speicher.allCases, id: \.self) { domain in
                Toggle(domain.displayName, isOn: Binding(
                    get: { allowed.contains(domain) },
                    set: { enabled in
                        if enabled { allowed.insert(domain) } else { allowed.remove(domain) }
                        save()
                    }
                ))
            }
            Text("Änderungen wirken sofort für den nächsten Aufruf.")
                .font(.caption).foregroundStyle(Palette.muted)
        }
        .padding(14)
        .frame(width: 260)
        .onDisappear { commitNameIfChanged() }
    }

    private func commitNameIfChanged() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != initialName else { return }
        onChange(trimmed, allowed)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        onChange(trimmed.isEmpty ? initialName : trimmed, allowed)
    }
}

private struct MCPAddClientSheet: View {
    let host: MCPServerHost
    @Environment(\.dismiss) private var dismiss
    @State private var preset: MCPClientPreset = .t3Code
    @State private var name = MCPClientPreset.t3Code.defaultName
    @State private var allowedDomains: Set<Speicher> = MCPClientRecord.defaultDomains
    @State private var createdToken: String?
    @State private var createdClient: MCPClientRecord?
    @State private var errorMessage: String?
    @State private var copiedKind: String?

    var body: some View {
        if let token = createdToken, let client = createdClient {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Zugang „\(client.name)“ angelegt").font(.title2.weight(.semibold))
                    Text("Der Schlüssel wird nur einmal angezeigt. Auf diesem Mac speichert Atlas nur seinen Hash.")
                        .font(.callout).foregroundStyle(Palette.muted)
                }
                Picker("Format", selection: $preset) {
                    ForEach(MCPClientPreset.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                Text(preset.hint).font(.callout).foregroundStyle(Palette.muted)
                ScrollView {
                    Text(preset.snippet(address: host.address, token: token))
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(height: 120)
                .background(Palette.fill, in: .rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.line) }
                HStack(spacing: 10) {
                    Button(copiedKind == "snippet" ? "Kopiert" : "Konfiguration kopieren", systemImage: "doc.on.doc") {
                        copySecret(preset.snippet(address: host.address, token: token), tag: "snippet")
                    }
                    .buttonStyle(AtlasButtonStyle(prominent: true, compact: true))
                    Button(copiedKind == "header" ? "Kopiert" : "Nur Bearer-Header", systemImage: "key") {
                        copySecret("Bearer \(token)", tag: "header")
                    }
                    .buttonStyle(AtlasButtonStyle(compact: true))
                    Spacer()
                    Button("Fertig") { dismiss() }
                        .buttonStyle(AtlasButtonStyle(compact: true))
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 560)
        } else {
            FormSheet(
                title: "Client hinzufügen",
                subtitle: "Erzeugt einen eigenen Lese-Schlüssel für ein KI-Programm.",
                width: 500,
                height: 430,
                validation: errorMessage,
                primaryTitle: "Schlüssel erzeugen",
                primaryDisabled: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || allowedDomains.isEmpty,
                note: "Alle Werkzeuge lesen nur."
            ) {
                createClient()
            } content: {
                Section("Client") {
                    Picker("Vorlage", selection: $preset) {
                        ForEach(MCPClientPreset.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .onChange(of: preset) { oldValue, newValue in
                        if name == oldValue.defaultName || name.trimmingCharacters(in: .whitespaces).isEmpty {
                            name = newValue.defaultName
                        }
                    }
                    TextField("Name", text: $name)
                }
                Section("Freigegebene Bereiche") {
                    ForEach(Speicher.allCases, id: \.self) { domain in
                        Toggle(domain.displayName, isOn: Binding(
                            get: { allowedDomains.contains(domain) },
                            set: { enabled in
                                if enabled { allowedDomains.insert(domain) } else { allowedDomains.remove(domain) }
                            }
                        ))
                    }
                    Text("Gesundheit enthält Arztrechnungen und Bescheide – deshalb standardmäßig aus und bewusst einschaltbar.")
                        .font(.caption).foregroundStyle(Palette.muted)
                }
            }
        }
    }

    private func createClient() {
        do {
            let result = try host.addClient(name: name, allowedDomains: allowedDomains)
            createdClient = result.client
            createdToken = result.token
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func copySecret(_ text: String, tag: String) {
        // Enthält den Schlüssel: nicht aufs iPhone übertragen und von Zwischenablage-Programmen nicht festhalten lassen.
        let board = NSPasteboard.general
        board.prepareForNewContents(with: .currentHostOnly)
        board.setString(text, forType: .string)
        board.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        copiedKind = tag
        Task {
            try? await Task.sleep(for: .seconds(2))
            if copiedKind == tag { copiedKind = nil }
        }
    }
}

private struct MCPStatusLabelStyle: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: 8)).foregroundStyle(color)
            configuration.title
        }
    }
}

private struct MCPAccessRow: View {
    let entry: MCPAccessEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(entry.time.formatted(.dateTime.day().month().hour().minute()))
                .font(.callout).monospacedDigit().foregroundStyle(Palette.muted)
                .frame(width: 112, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(AtlasTools.title(for: entry.tool))
                    if let clientName = entry.clientName {
                        Text(clientName)
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Palette.fill, in: .capsule)
                            .foregroundStyle(Palette.muted)
                    }
                    if let ms = entry.durationMS {
                        Text("\(ms) ms")
                            .font(.caption2).monospacedDigit().foregroundStyle(Palette.muted)
                    }
                }
                if let arguments = entry.arguments {
                    Text(arguments).font(.caption).foregroundStyle(Palette.muted).lineLimit(1)
                }
                if let detail = entry.errorDetail, entry.outcome != .ok {
                    Text(detail).font(.caption).foregroundStyle(Palette.orange).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            switch entry.outcome {
            case .ok: EmptyView()
            case .fehler: Text("Fehler").font(.caption).foregroundStyle(Palette.orange)
            case .gesperrt: Text("Abgelehnt").font(.caption).foregroundStyle(Palette.orange)
            }
        }
        .padding(.vertical, 7)
    }
}
