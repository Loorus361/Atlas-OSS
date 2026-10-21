import Foundation
import GRDB

/// Erst nach vollständig geprüften SQLite-Kopien wird ein Tagesordner veröffentlicht.
/// Eigene Quelle/Zielparameter erlauben Wiederherstellungsproben ausschließlich mit Testdaten.
enum DatabaseBackup {
    static func run(sources: [URL], root: URL, now: Date, keepDays: Int = 30, additionalFiles: [URL] = []) throws {
        let fm = FileManager.default
        let day = dateName(now)
        let target = root.appending(path: day, directoryHint: .isDirectory)
        guard !fm.fileExists(atPath: target.path) else { return }
        let temporary = root.appending(path: ".\(day)-\(UUID().uuidString)-unvollständig", directoryHint: .isDirectory)
        try fm.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temporary) }
        for source in sources {
            // Eine fehlende Datenbank darf nicht als erfolgreiche vollständige Sicherung gelten.
            var configuration = Configuration()
            configuration.readonly = true
            configuration.busyMode = .timeout(10)
            let queue = try DatabaseQueue(path: source.path, configuration: configuration)
            defer { try? queue.close() }
            let copy = temporary.appending(path: source.deletingLastPathComponent().lastPathComponent + "-" + source.lastPathComponent)
            try queue.inDatabase { try $0.execute(sql: "VACUUM INTO ?", arguments: [copy.path]) }
            let restored = try DatabaseQueue(path: copy.path, configuration: configuration)
            defer { try? restored.close() }
            let check = try restored.read { try String.fetchOne($0, sql: "PRAGMA integrity_check") }
            guard check == "ok" else { throw BackupError.invalidCopy }
        }
        for source in additionalFiles {
            let copy = temporary.appending(path: source.deletingLastPathComponent().lastPathComponent + "-" + source.lastPathComponent)
            try fm.copyItem(at: source, to: copy)
        }
        guard !sources.isEmpty else { throw BackupError.noSources }
        try fm.moveItem(at: temporary, to: target)
        let cutoff = dateName(Calendar(identifier: .gregorian).date(byAdding: .day, value: -(keepDays - 1), to: now)!)
        for name in try fm.contentsOfDirectory(atPath: root.path)
        where name.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil && name < cutoff {
            try fm.removeItem(at: root.appending(path: name))
        }
    }

    static func dateName(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day().dateSeparator(.dash))
    }

    private enum BackupError: Error { case invalidCopy, noSources }
}
