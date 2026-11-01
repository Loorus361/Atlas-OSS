import SwiftUI
import Darwin

/// Einstellungen → KI-Zugriff: Schalter, Zustand und Zugriffsprotokoll des MCP-Servers (docs/ENTWICKLUNG.md).
struct MCPAccessPage: View {
    @State private var state: MCPAccessState?
    @State private var failure: String?
    private let control = MCPControl.standard()

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Surface {
                VStack(alignment: .leading, spacing: 16) {
                    Toggle(isOn: Binding(get: { state?.enabled ?? control.isEnabled }, set: setEnabled)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Zugriff für Claude").font(.title2.weight(.semibold))
                            Text("Claude kann Atlas-Daten nur lesen, nie ändern. Ausschalten wirkt sofort, auch in laufenden Sitzungen.")
                                .font(.callout).foregroundStyle(Palette.muted)
                        }
                    }
                    .toggleStyle(.switch)
                    if let state {
                        Divider()
                        LabeledContent("Status") {
                            Label(state.statusText, systemImage: "circle.fill")
                                .labelStyle(MCPStatusLabelStyle(color: state.statusColor))
                        }
                        if !state.isTestInstance {
                            LabeledContent("Laufende Sitzungen", value: "\(state.sessions)")
                        }
                        if !state.isTestInstance, !state.installed {
                            Text("Einrichten mit script/install_atlas_mcp.sh.").font(.callout).foregroundStyle(Palette.muted)
                        }
                    }
                    if let failure { Text(failure).font(.callout).foregroundStyle(.red) }
                }
            }
            Surface {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Zugriffsprotokoll").font(.title2.weight(.semibold))
                    Text("Bleibt auf diesem Mac. Festgehalten wird, was gefragt wurde, nicht die Antworten.")
                        .font(.callout).foregroundStyle(Palette.muted)
                    if let entries = state?.entries, !entries.isEmpty {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(entries) { entry in
                                MCPAccessRow(entry: entry)
                                if entry.id != entries.last?.id { Divider() }
                            }
                        }
                    } else {
                        Text("Noch keine Zugriffe.").foregroundStyle(Palette.muted).padding(.vertical, 8)
                    }
                }
            }
        }
        .task {
            // Der Server ist ein anderes Programm und meldet sich nicht bei der App, daher Nachsehen, solange die Seite offen ist.
            var registered = false
            while !Task.isCancelled {
                let control = control
                let known = registered
                var loaded = await Task.detached {
                    MCPAccessState.load(control: control, registered: known || MCPAccessState.isRegisteredInClaude())
                }.value
                registered = loaded.registered
                // Erst nach dem Warten lesen, damit ein Klick währenddessen nicht überschrieben wird.
                loaded.enabled = control.isEnabled
                state = loaded
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func setEnabled(_ enabled: Bool) {
        do {
            try control.setEnabled(enabled)
            state?.enabled = enabled
            failure = nil
        } catch {
            failure = error.localizedDescription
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
                Text(MCPAccessState.toolTitle(entry.tool))
                if let arguments = entry.arguments {
                    Text(arguments).font(.caption).foregroundStyle(Palette.muted).lineLimit(1)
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

/// Was die Seite anzeigt; wird außerhalb des Hauptthreads gelesen.
private struct MCPAccessState: Sendable {
    var enabled: Bool
    let isTestInstance: Bool
    let registered: Bool
    let installed: Bool
    let sessions: Int
    let entries: [MCPAccessEntry]

    var statusText: String {
        if isTestInstance { return enabled ? "Prüfinstanz, der echte Server bleibt unberührt" : "Prüfinstanz, ausgeschaltet" }
        if !enabled { return "Ausgeschaltet" }
        if !installed { return "Nicht eingerichtet" }
        return sessions > 0 ? "Verbunden" : "Bereit, Claude startet den Server bei Bedarf"
    }

    var statusColor: Color {
        if isTestInstance || !enabled { return Palette.muted }
        if !installed { return Palette.orange }
        return Palette.green
    }

    static func load(control: MCPControl, registered: Bool) -> MCPAccessState {
        let binary = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/bin/atlas-mcp")
        return MCPAccessState(enabled: control.isEnabled,
                              isTestInstance: control.isTestInstance,
                              registered: registered,
                              installed: registered && FileManager.default.isExecutableFile(atPath: binary.path),
                              sessions: runningServers(),
                              entries: control.recentEntries())
    }

    /// Jede Claude-Sitzung startet ihren eigenen Serverprozess.
    private static func runningServers() -> Int {
        var pids = [pid_t](repeating: 0, count: 4096)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard count > 0 else { return 0 }
        return pids.prefix(Int(count)).count { pid in
            var name = [CChar](repeating: 0, count: 256)
            return proc_name(pid, &name, UInt32(name.count)) > 0 && String(cString: name) == "atlas-mcp"
        }
    }

    static func isRegisteredInClaude() -> Bool {
        let config = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude.json")
        guard let data = try? Data(contentsOf: config),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let servers = root["mcpServers"] as? [String: Any] else { return false }
        return servers["atlas"] != nil
    }

    static func toolTitle(_ tool: String) -> String {
        switch tool {
        case "atlas_ueberblick": "Überblick"
        case "gassi_letzte_runde": "Letzte Gassirunde"
        case "gassi_runden": "Gassirunden"
        case "rosie_fuetterung": "Fütterung"
        case "rosie_medikamente": "Medikamente"
        case "rosie_pflege": "Pflege"
        case "rosie_gewicht": "Rosies Gewicht"
        case "privat": "Privat"
        case "notizen": "Notizen"
        default: tool
        }
    }
}
