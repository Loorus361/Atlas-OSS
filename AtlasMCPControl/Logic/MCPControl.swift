import Foundation

/// Ein Zugriff über den MCP-Server. Antworten werden nie gespeichert, nur was gefragt wurde.
struct MCPAccessEntry: Codable, Identifiable, Equatable, Sendable {
    enum Outcome: String, Codable, Sendable { case ok, fehler, gesperrt }
    var id = UUID()
    let time: Date
    let tool: String
    let arguments: String?
    let client: String?
    let outcome: Outcome
}

/// Schalter und Zugriffsprotokoll, geteilt zwischen Mac-App und MCP-Server (zwei getrennte Programme): Der Server wird
/// von Claude gestartet, nicht von der App; beide verständigen sich über diesen Ordner. Der Server prüft den Schalter
/// bei jedem Aufruf, er wirkt also sofort und auch, wenn die App geschlossen ist.
struct MCPControl: Sendable {
    let directory: URL
    var maxLogBytes = 256 * 1024

    init(directory: URL) { self.directory = directory }

    /// `ATLAS_MCP_DIR` setzt den Ordner; Prüfspeicher (auch Atlas Beta) bekommen einen eigenen neben ihren Daten.
    static func standard(environment: [String: String] = ProcessInfo.processInfo.environment,
                         home: URL = FileManager.default.homeDirectoryForCurrentUser) -> MCPControl {
        if let custom = environment["ATLAS_MCP_DIR"], !custom.isEmpty {
            return MCPControl(directory: URL(fileURLWithPath: custom))
        }
        if let store = environment["ATLAS_TEST_STORE"], !store.isEmpty {
            return MCPControl(directory: URL(fileURLWithPath: store + "-mcp"))
        }
        return MCPControl(directory: home.appending(path: "Library/Application Support/Atlas MCP"))
    }

    private var lockFile: URL { directory.appending(path: "ausgeschaltet") }
    private var logFile: URL { directory.appending(path: "zugriffe.jsonl") }
    private var oldLogFile: URL { directory.appending(path: "zugriffe.alt.jsonl") }

    var isEnabled: Bool { !FileManager.default.fileExists(atPath: lockFile.path) }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            if !isEnabled { try FileManager.default.removeItem(at: lockFile) }
        } else {
            try prepareDirectory()
            try Data().write(to: lockFile)
        }
    }

    /// Schreibt eine Zeile. Mehrere Server können gleichzeitig laufen: Jede Zeile ist ein einzelner Anhängevorgang, und
    /// ein zu großes Protokoll wird nur umbenannt, nicht umgeschrieben. Fehler bremsen den Server nicht.
    func record(_ entry: MCPAccessEntry) {
        guard (try? prepareDirectory()) != nil, let data = try? Self.encoder.encode(entry) else { return }
        let descriptor = open(logFile.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
        guard descriptor >= 0 else { return }
        defer { close(descriptor) }
        let line = data + Data("\n".utf8)
        _ = line.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
        var info = stat()
        if fstat(descriptor, &info) == 0, info.st_size > maxLogBytes {
            rename(logFile.path, oldLogFile.path)
        }
    }

    /// Neueste Einträge zuerst; beschädigte Zeilen werden übersprungen.
    func recentEntries(limit: Int = 100) -> [MCPAccessEntry] {
        var entries = Array(Self.tail(of: logFile).reversed())
        if entries.count < limit { entries += Self.tail(of: oldLogFile).reversed() }
        return Array(entries.prefix(limit))
    }

    private func prepareDirectory() throws {
        // Nur für Carlos' Benutzer lesbar: Das Protokoll enthält z. B. Suchbegriffe.
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }

    /// Liest nur das Dateiende: Die App fragt das Protokoll regelmäßig ab, solange die Seite offen ist.
    private static func tail(of url: URL, bytes: UInt64 = 64 * 1024) -> [MCPAccessEntry] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return [] }
        let start = size > bytes ? size - bytes : 0
        guard (try? handle.seek(toOffset: start)) != nil, let data = try? handle.readToEnd() else { return [] }
        var lines = data.split(separator: UInt8(ascii: "\n"))
        if start > 0, !lines.isEmpty { lines.removeFirst() }
        return lines.compactMap { try? decoder.decode(MCPAccessEntry.self, from: Data($0)) }
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
