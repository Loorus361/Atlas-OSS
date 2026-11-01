import SwiftUI
import AppKit

/// Einstellungen → KI-Zugriff: Schalter, Adresse und Zugriffsprotokoll des MCP-Servers (docs/ENTWICKLUNG.md).
struct MCPAccessPage: View {
    private let host = MCPServerHost.shared
    @State private var entries: [MCPAccessEntry] = []
    @State private var failure: String?
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Surface {
                VStack(alignment: .leading, spacing: 16) {
                    Toggle(isOn: Binding(get: { host.isOn }, set: { host.setEnabled($0) })) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("MCP-Server").font(.title2.weight(.semibold))
                            Text("KI-Programme können Atlas-Daten über ihn nur lesen, nie ändern. Er läuft, solange Atlas geöffnet ist, und ist nur von diesem Mac aus erreichbar.")
                                .font(.callout).foregroundStyle(Palette.muted)
                        }
                    }
                    .toggleStyle(.switch)
                    Divider()
                    LabeledContent("Status") {
                        Label(statusText, systemImage: "circle.fill").labelStyle(MCPStatusLabelStyle(color: statusColor))
                    }
                    LabeledContent("Adresse") {
                        Text(host.address).monospaced().textSelection(.enabled)
                    }
                    HStack {
                        Button(copied ? "Kopiert" : "Einrichtungsbefehl für Claude Code kopieren", systemImage: "doc.on.doc", action: copyCommand)
                            .buttonStyle(AtlasButtonStyle(compact: true))
                        Spacer()
                    }
                    Text("Der Befehl enthält den Zugangsschlüssel. Einmal im Terminal ausführen, danach findet Claude den Server selbst.")
                        .font(.callout).foregroundStyle(Palette.muted)
                    if let failure { Text(failure).font(.callout).foregroundStyle(.red) }
                }
            }
            Surface {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Zugriffsprotokoll").font(.title2.weight(.semibold))
                    Text("Bleibt auf diesem Mac. Festgehalten wird, was gefragt wurde, nicht die Antworten.")
                        .font(.callout).foregroundStyle(Palette.muted)
                    if entries.isEmpty {
                        Text("Noch keine Zugriffe.").foregroundStyle(Palette.muted).padding(.vertical, 8)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(entries) { entry in
                                MCPAccessRow(entry: entry)
                                if entry.id != entries.last?.id { Divider() }
                            }
                        }
                    }
                }
            }
        }
        .task {
            let control = host.control
            while !Task.isCancelled {
                entries = await Task.detached { control.recentEntries() }.value
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private var statusText: String {
        let prefix = host.control.isTestInstance ? "Prüfinstanz: " : ""
        return switch host.status {
        case .off: prefix + "Ausgeschaltet"
        case .starting: prefix + "Startet …"
        case .running: prefix + "Läuft"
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

    private func copyCommand() {
        do {
            let command = try host.claudeCommand()
            // Enthält den Schlüssel: nicht aufs iPhone übertragen und von Zwischenablage-Programmen nicht festhalten lassen.
            let board = NSPasteboard.general
            board.prepareForNewContents(with: .currentHostOnly)
            board.setString(command, forType: .string)
            board.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
            failure = nil
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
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
                Text(MCPToolTitle.text(entry.tool))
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

private enum MCPToolTitle {
    static func text(_ tool: String) -> String {
        switch tool {
        case MCPAccessEntry.badKeyTool: "Anfrage ohne gültigen Schlüssel"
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
