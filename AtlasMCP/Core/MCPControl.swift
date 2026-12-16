import CryptoKit
import Foundation

/// Ein Zugriff über den MCP-Server. Antworten werden nie gespeichert, nur was gefragt wurde.
struct MCPAccessEntry: Codable, Identifiable, Equatable, Sendable {
    enum Outcome: String, Codable, Sendable { case ok, fehler, gesperrt }
    /// Steht statt eines Werkzeugs im Protokoll, wenn jemand ohne gültigen Schlüssel fragt.
    static let badKeyTool = "ungueltiger_schluessel"
    var id = UUID()
    let time: Date
    let tool: String
    let arguments: String?
    let outcome: Outcome
    var clientID: UUID? = nil
    var clientName: String? = nil
    var durationMS: Int? = nil
    var errorDetail: String? = nil
}

/// Ein autorisierter MCP-Client (benannter Schlüssel, migrierter bisheriger Schlüssel oder künftig OAuth).
/// Auf der Platte liegt nur der SHA-256-Hash des Schlüssels, nie der Klartext.
struct MCPClientRecord: Codable, Identifiable, Equatable, Sendable {
    enum AuthKind: String, Codable, Sendable { case token, legacy, oauth }

    static let defaultDomains: Set<Speicher> = [.rosie, .gassi, .pflege, .privat]
    static let allDomains: Set<Speicher> = Set(Speicher.allCases)

    var id = UUID()
    var name: String
    var authKind: AuthKind
    var tokenHash: String
    var isEnabled: Bool
    var allowedDomains: Set<Speicher>
    var createdAt: Date
    var lastUsedAt: Date? = nil
    var lastClientAgent: String? = nil
    var revokedAt: Date? = nil

    var isActive: Bool { revokedAt == nil && isEnabled }
}

/// Schalter, autorisierte Clients und Zugriffsprotokoll des MCP-Servers in einem Ordner, der nur für Carlos' Benutzer lesbar ist.
struct MCPControl: Sendable {
    let directory: URL
    var maxLogBytes = 256 * 1024

    /// Eigener Ordner statt des echten: Der Schalter steuert dann nicht den Server, den echte Clients nutzen.
    let isTestInstance: Bool
    let port: UInt16

    init(directory: URL, isTestInstance: Bool = false, port: UInt16 = 47821) {
        self.directory = directory
        self.isTestInstance = isTestInstance
        self.port = port
    }

    private static func testStoreKeys(_ environment: [String: String]) -> [String] {
        let custom = environment.keys.filter { $0 != "ATLAS_TEST_STORE" && $0.hasPrefix("ATLAS_") && $0.hasSuffix("_STORE") }
        return ["ATLAS_TEST_STORE"] + custom.sorted()
    }

    static func isTestEnvironment(_ environment: [String: String]) -> Bool {
        (testStoreKeys(environment) + ["ATLAS_MCP_DIR"]).contains { !(environment[$0] ?? "").isEmpty }
    }

    /// `ATLAS_MCP_DIR` setzt den Ordner, `ATLAS_MCP_PORT` den Port. Jeder Prüfspeicher (auch Atlas Beta) bekommt einen eigenen neben seinen Daten,
    /// damit eine Prüfung nie den echten Schalter oder das echte Protokoll berührt.
    static func standard(environment: [String: String] = ProcessInfo.processInfo.environment,
                         home: URL = FileManager.default.homeDirectoryForCurrentUser) -> MCPControl {
        let testPort = environment["ATLAS_MCP_PORT"].flatMap(UInt16.init) ?? 47822
        if let custom = environment["ATLAS_MCP_DIR"], !custom.isEmpty {
            return MCPControl(directory: URL(fileURLWithPath: custom), isTestInstance: true, port: testPort)
        }
        if let store = testStoreKeys(environment).lazy.compactMap({ environment[$0] }).first(where: { !$0.isEmpty }) {
            return MCPControl(directory: URL(fileURLWithPath: store + "-mcp"), isTestInstance: true, port: testPort)
        }
        return MCPControl(directory: home.appending(path: "Library/Application Support/Atlas MCP"))
    }

    private var lockFile: URL { directory.appending(path: "ausgeschaltet") }
    private var tokenFile: URL { directory.appending(path: "zugang") }
    private var clientsFile: URL { directory.appending(path: "clients.json") }
    private var clientsLockFile: URL { directory.appending(path: "clients.sperre") }
    private var logFile: URL { directory.appending(path: "zugriffe.jsonl") }
    private var oldLogFile: URL { directory.appending(path: "zugriffe.alt.jsonl") }
    private var logLockFile: URL { directory.appending(path: "zugriffe.sperre") }

    var isEnabled: Bool { !FileManager.default.fileExists(atPath: lockFile.path) }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            if !isEnabled { try FileManager.default.removeItem(at: lockFile) }
        } else {
            try prepareDirectory()
            try Data().write(to: lockFile)
        }
    }

    /// Bisheriger Einzel-Schlüssel (Kompatibilität); bei Vorhandensein wird er einmalig in `clients.json` übernommen.
    func accessToken() throws -> String {
        if FileManager.default.fileExists(atPath: tokenFile.path) {
            let saved = try String(contentsOf: tokenFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !saved.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            return saved
        }
        try prepareDirectory()
        let token = Self.generateToken()
        guard FileManager.default.createFile(atPath: tokenFile.path, contents: Data(token.utf8),
                                             attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return token
    }

    // MARK: Autorisierte Clients

    /// Übernimmt einen vorhandenen Alt-Schlüssel (`zugang`) genau einmal als Client „Bisheriger Zugang“,
    /// damit bestehende Einrichtungen (z. B. Claude Code) ohne Unterbrechung weiterlaufen.
    func migrateLegacyTokenIfNeeded() throws {
        guard !FileManager.default.fileExists(atPath: clientsFile.path),
              FileManager.default.fileExists(atPath: tokenFile.path) else { return }
        try withClientsLock {
            guard !FileManager.default.fileExists(atPath: clientsFile.path) else { return }
            let raw = try String(contentsOf: tokenFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return }
            let legacy = MCPClientRecord(
                name: "Bisheriger Zugang",
                authKind: .legacy,
                tokenHash: Self.hashToken(raw),
                isEnabled: true,
                allowedDomains: MCPClientRecord.defaultDomains,
                createdAt: (try? FileManager.default.attributesOfItem(atPath: tokenFile.path)[.creationDate] as? Date) ?? .now
            )
            try writeClientsUnlocked([legacy])
        }
    }

    /// Alle nicht widerrufenen Clients (neueste zuerst). Legt beim bloßen Lesen keinen Ordner an.
    func clients() -> [MCPClientRecord] {
        guard hasClientStateOnDisk else { return [] }
        try? migrateLegacyTokenIfNeeded()
        return (try? withClientsLock {
            try readClientsUnlocked().filter { $0.revokedAt == nil }.sorted { $0.createdAt > $1.createdAt }
        }) ?? []
    }

    func client(id: UUID) -> MCPClientRecord? {
        guard hasClientStateOnDisk else { return nil }
        try? migrateLegacyTokenIfNeeded()
        return try? withClientsLock {
            try readClientsUnlocked().first { $0.id == id && $0.revokedAt == nil }
        }
    }

    private var hasClientStateOnDisk: Bool {
        FileManager.default.fileExists(atPath: clientsFile.path)
            || FileManager.default.fileExists(atPath: tokenFile.path)
    }

    /// Erzeugt einen neuen Client und gibt den Klartext-Schlüssel einmalig zurück; gespeichert wird nur der SHA-256-Hash.
    func createClient(name: String, allowedDomains: Set<Speicher> = MCPClientRecord.defaultDomains,
                      authKind: MCPClientRecord.AuthKind = .token) throws -> (client: MCPClientRecord, token: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ToolError("Bitte einen Namen für den Client angeben.") }
        try prepareDirectory()
        try migrateLegacyTokenIfNeeded()
        let token = Self.generateToken()
        let record = MCPClientRecord(
            name: String(trimmed.prefix(80)),
            authKind: authKind,
            tokenHash: Self.hashToken(token),
            isEnabled: true,
            allowedDomains: allowedDomains,
            createdAt: .now
        )
        try withClientsLock {
            var all = try readClientsUnlocked()
            all.append(record)
            try writeClientsUnlocked(all)
        }
        return (record, token)
    }

    func setClientEnabled(_ id: UUID, enabled: Bool) throws {
        try migrateLegacyTokenIfNeeded()
        try withClientsLock {
            var all = try readClientsUnlocked()
            guard let index = all.firstIndex(where: { $0.id == id && $0.revokedAt == nil }) else {
                throw ToolError("Client nicht gefunden.")
            }
            all[index].isEnabled = enabled
            try writeClientsUnlocked(all)
        }
    }

    func updateClient(_ id: UUID, name: String? = nil, allowedDomains: Set<Speicher>? = nil) throws {
        try migrateLegacyTokenIfNeeded()
        try withClientsLock {
            var all = try readClientsUnlocked()
            guard let index = all.firstIndex(where: { $0.id == id && $0.revokedAt == nil }) else {
                throw ToolError("Client nicht gefunden.")
            }
            if let name {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { throw ToolError("Bitte einen Namen für den Client angeben.") }
                all[index].name = String(trimmed.prefix(80))
            }
            if let allowedDomains {
                all[index].allowedDomains = allowedDomains
            }
            try writeClientsUnlocked(all)
        }
    }

    /// Widerruft einen Client dauerhaft und löscht seinen Schlüssel-Hash (bei Legacy-Clients auch die alte `zugang`-Datei).
    func revokeClient(_ id: UUID) throws {
        try migrateLegacyTokenIfNeeded()
        try withClientsLock {
            var all = try readClientsUnlocked()
            guard let index = all.firstIndex(where: { $0.id == id && $0.revokedAt == nil }) else { return }
            let wasLegacy = all[index].authKind == .legacy
            all[index].revokedAt = .now
            all[index].isEnabled = false
            all[index].tokenHash = ""
            try writeClientsUnlocked(all)
            if wasLegacy, FileManager.default.fileExists(atPath: tokenFile.path) {
                try? FileManager.default.removeItem(at: tokenFile)
            }
        }
    }

    /// Vermerkt den letzten Zugriff (und optional den gemeldeten Client-Agenten aus `initialize`), gedrosselt auf 15 s
    /// bei unverändertem Agenten, damit schnelle Werkzeugfolgen die Datei nicht unnötig neu schreiben.
    func touchClient(_ id: UUID, agent: String? = nil, now: Date = .now) {
        let cleanAgent = agent?.trimmingCharacters(in: .whitespacesAndNewlines)
        let truncatedAgent = cleanAgent.flatMap { $0.isEmpty ? nil : String($0.prefix(80)) }
        _ = try? withClientsLock {
            var all = try readClientsUnlocked()
            guard let index = all.firstIndex(where: { $0.id == id && $0.revokedAt == nil }) else { return }
            let agentChanged = truncatedAgent != nil && truncatedAgent != all[index].lastClientAgent
            let recentlyTouched = all[index].lastUsedAt.map { now.timeIntervalSince($0) < 15 } ?? false
            guard agentChanged || !recentlyTouched else { return }
            all[index].lastUsedAt = now
            if let truncatedAgent { all[index].lastClientAgent = truncatedAgent }
            try writeClientsUnlocked(all)
        }
    }

    /// Prüft einen Bearer-Schlüssel gegen alle nicht widerrufenen Clients per SHA-256 und Vergleich in konstanter Zeit.
    func authenticate(token: String) -> MCPClientRecord? {
        guard !token.isEmpty, hasClientStateOnDisk else { return nil }
        try? migrateLegacyTokenIfNeeded()
        let givenHash = Array(Self.hashToken(token).utf8)
        let candidates = (try? withClientsLock { try readClientsUnlocked() }) ?? []
        var matched: MCPClientRecord?
        for client in candidates where client.revokedAt == nil && !client.tokenHash.isEmpty {
            if Self.constantTimeEqual(givenHash, Array(client.tokenHash.utf8)) {
                matched = client
            }
        }
        return matched
    }

    static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        for index in bytes.indices { bytes[index] = UInt8.random(in: .min ... .max) }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func hashToken(_ token: String) -> String {
        let digest = SHA256.hash(data: Data(token.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func constantTimeEqual(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return false }
        return zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    // MARK: Zugriffsprotokoll

    /// Schreibt eine Zeile, `false` wenn das nicht gelang. Abfragen laufen gleichzeitig: Die Sperrdatei hält Schreiben und
    /// Umbenennen eines zu großen Protokolls zusammen, sonst überschriebe eine Abfrage die ältere Generation.
    @discardableResult
    func record(_ entry: MCPAccessEntry) -> Bool {
        guard (try? prepareDirectory()) != nil, let data = try? Self.encoder.encode(entry) else { return false }
        let gate = open(logLockFile.path, O_RDWR | O_CREAT, 0o600)
        guard gate >= 0 else { return false }
        defer { close(gate) }
        guard flock(gate, LOCK_EX) == 0 else { return false }
        let descriptor = open(logFile.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        let line = data + Data("\n".utf8)
        guard line.withUnsafeBytes({ write(descriptor, $0.baseAddress, $0.count) }) == line.count else { return false }
        var info = stat()
        if fstat(descriptor, &info) == 0, info.st_size > maxLogBytes {
            rename(logFile.path, oldLogFile.path)
        }
        return true
    }

    /// Leert das lokale Zugriffsprotokoll sauber unter Dateisperre.
    func clearLog() throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        let gate = open(logLockFile.path, O_RDWR | O_CREAT, 0o600)
        guard gate >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(gate) }
        guard flock(gate, LOCK_EX) == 0 else { throw CocoaError(.fileWriteUnknown) }
        for url in [logFile, oldLogFile] where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    /// Neueste Einträge zuerst; beschädigte Zeilen werden übersprungen.
    func recentEntries(limit: Int = 100) -> [MCPAccessEntry] {
        var entries = Array(Self.tail(of: logFile, limit: limit).reversed())
        if entries.count < limit { entries += Self.tail(of: oldLogFile, limit: limit).reversed() }
        return Array(entries.prefix(limit))
    }

    // MARK: Interne Dateisperren

    private func prepareDirectory() throws {
        // Nur für Carlos' Benutzer lesbar: Hier liegen Schlüssel-Hashes und Zugriffsprotokoll.
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }

    private func withClientsLock<T>(_ body: () throws -> T) throws -> T {
        try prepareDirectory()
        let gate = open(clientsLockFile.path, O_RDWR | O_CREAT, 0o600)
        guard gate >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(gate) }
        guard flock(gate, LOCK_EX) == 0 else { throw CocoaError(.fileWriteUnknown) }
        return try body()
    }

    private func readClientsUnlocked() throws -> [MCPClientRecord] {
        guard FileManager.default.fileExists(atPath: clientsFile.path) else { return [] }
        let data = try Data(contentsOf: clientsFile)
        return try Self.decoder.decode([MCPClientRecord].self, from: data)
    }

    private func writeClientsUnlocked(_ records: [MCPClientRecord]) throws {
        let data = try Self.encoder.encode(records)
        let temp = directory.appending(path: "clients.\(UUID().uuidString).tmp")
        guard FileManager.default.createFile(atPath: temp.path, contents: data,
                                             attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        guard rename(temp.path, clientsFile.path) == 0 else {
            try? FileManager.default.removeItem(at: temp)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    /// Liest nur das Dateiende: Die App fragt das Protokoll regelmäßig ab, solange die Seite offen ist.
    private static func tail(of url: URL, limit: Int, bytes: UInt64 = 64 * 1024) -> [MCPAccessEntry] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return [] }
        let start = size > bytes ? size - bytes : 0
        guard (try? handle.seek(toOffset: start)) != nil, let data = try? handle.readToEnd() else { return [] }
        var lines = data.split(separator: UInt8(ascii: "\n"))
        if start > 0, !lines.isEmpty { lines.removeFirst() }
        let decoder = decoder
        return lines.suffix(limit).compactMap { try? decoder.decode(MCPAccessEntry.self, from: Data($0)) }
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
