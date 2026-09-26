import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct AtlasBackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw FeedingFailure.invalid("Die Datei konnte nicht gelesen werden.") }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct FeedingDataPage: View {
    let workspace: FeedingWorkspace
    @State private var importing = false
    @State private var restoring = false
    @State private var exporting = false
    @State private var exportRequest = 0
    @State private var backup = AtlasBackupFile(data: Data())
    @State private var fileError: String?
    @State private var exportNotice: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Surface {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Lokaler Arbeitsstand").font(.title2.weight(.semibold))
                    Text("Fütterungen, Korrekturen und Medikamentengaben werden auf diesem Mac gespeichert. Es findet kein Austausch mit der Web-App statt.")
                    Text("Lokale Änderungen bleiben erhalten. Für den späteren Wechsel von der Web-App wird die Übernahme gesondert abgestimmt.")
                        .font(.callout).foregroundStyle(Palette.muted)
                    Text("\(workspace.document.days.count) lokal gespeicherte Tage · \(workspace.document.administrations.filter { $0.voidedAt == nil }.count) lokale Medikamentengaben")
                        .font(.callout)
                    if let location = workspace.storageURL {
                        HStack {
                            Text(location.path).font(.caption).foregroundStyle(Palette.muted).textSelection(.enabled)
                            Spacer()
                            Button("Im Finder zeigen", systemImage: "folder") {
                                NSWorkspace.shared.activateFileViewerSelecting([location])
                            }.buttonStyle(AtlasButtonStyle(compact: true))
                        }
                    }
                    HStack {
                        Button("Sicherung exportieren") {
                            do { backup = AtlasBackupFile(data: try workspace.backup()); exportRequest += 1 }
                            catch { fileError = error.localizedDescription }
                        }.buttonStyle(AtlasButtonStyle()).disabled(!workspace.writable)
                        Button("Sicherung wiederherstellen") { restoring = true; importing = true }.buttonStyle(AtlasButtonStyle())
                    }
                }
            }
            Surface {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Historie aus Rosies Tagebuch").font(.title2.weight(.semibold))
                    if let archive = workspace.archive {
                        Text("Übernommen: \(archive.days.count) Tage · \(archive.rows("meal_records").count) Mahlzeit-Datensätze")
                        Text("\(archive.rows("meal_allocations").count) Futterpositionen · \(archive.rows("meal_medications").count) Medikamenten-Einträge")
                        Text("Export vom \(archive.exportedAt.formatted(.dateTime.day().month().year().hour().minute()))")
                        Text("Die ursprüngliche Exportdatei ist vollständig im Datenstand und in jeder Sicherung enthalten. Ein zweiter Import überschreibt diesen Stand nicht.")
                            .font(.callout).foregroundStyle(Palette.muted)
                    } else {
                        Text("Einmalige Übernahme der bestehenden Historie einschließlich Planversionen, Mengen und Gabe-Zeitstempeln.")
                            .foregroundStyle(Palette.muted)
                        Button("Tagebuch-Export importieren") { restoring = false; importing = true }.buttonStyle(AtlasButtonStyle(prominent: true)).disabled(!workspace.writable)
                    }
                }
            }
            if let fileError { Text(fileError).foregroundStyle(.red) }
            if let exportNotice { Text(exportNotice).foregroundStyle(Palette.green) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in read(result, restore: restoring) }
        .onChange(of: exportRequest) { _, _ in exporting = true }
        .fileExporter(isPresented: $exporting, document: backup, contentType: .json, defaultFilename: "Atlas-Sicherung-\(workspace.today)") { result in
            switch result {
            case .success(let url): exportNotice = "Sicherung exportiert: \(url.lastPathComponent)"; fileError = nil
            case .failure(let error): fileError = error.localizedDescription
            }
        }
    }
    private func read(_ result: Result<URL, Error>, restore: Bool) {
        do {
            let url = try result.get()
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let success = restore ? workspace.restore(data) : workspace.importArchive(data)
            fileError = success ? nil : workspace.error
        } catch { fileError = error.localizedDescription }
    }
}
