import Foundation
import OSLog

/// Tägliche Mac-Sicherung; prüft auch bei länger laufender App stündlich und beim Aktivieren.
/// Beta und Prüfinstanzen schreiben niemals in den echten Sicherungsordner.
@MainActor enum DailyBackup {
    private static var schedule: Task<Void, Never>?
    private static var running = false
    private static let logger = Logger(subsystem: "org.example.Atlas", category: "Backup")

    static func start() {
        guard schedule == nil, allowed else { return }
        schedule = Task {
            while !Task.isCancelled {
                runIfDue()
                do { try await Task.sleep(for: .seconds(3600)) } catch { return }
            }
        }
    }

    private static var allowed: Bool {
        let env = ProcessInfo.processInfo.environment
        return !MacBeta.isBeta && env.keys.allSatisfy { !$0.hasPrefix("ATLAS_") || !$0.hasSuffix("_STORE") }
    }

    static func runIfDue() {
        guard allowed, !running else { return }
        running = true
        Task {
            defer { running = false }
            do {
                var sources = try [NotesDatabase.defaultURL(), RosieDatabase.defaultURL(), GassiDatabase.defaultURL(),
                                   CareDatabase.defaultURL(), PrivateDatabase.defaultURL(), HealthDatabase.defaultURL()]
                var additionalFiles: [URL] = []
                if SyncMode.current == .icloud {
                    let mirror = try CloudMirror.defaultURL()
                    sources.append(mirror)
                    let account = URL(fileURLWithPath: mirror.path + ".account")
                    if FileManager.default.fileExists(atPath: account.path) { additionalFiles.append(account) }
                }
                let backupSources = sources
                let backupFiles = additionalFiles
                let root = FileManager.default.homeDirectoryForCurrentUser
                    .appending(path: "Projekte/Atlas-Backup/Mac-Datenbanken", directoryHint: .isDirectory)
                try await Task.detached(priority: .utility) {
                    try DatabaseBackup.run(sources: backupSources, root: root, now: .now, additionalFiles: backupFiles)
                }.value
            } catch {
                logger.error("Tägliche Sicherung fehlgeschlagen; erneuter Versuch spätestens in einer Stunde: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
