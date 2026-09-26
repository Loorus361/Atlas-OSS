import Foundation

/// Private Sidecars, niemals im App-Group-Container. Prüf-Stores bekommen eigene Dateien daneben.
enum GassiRuntimeFiles {
    static func url(_ name: String) throws -> URL {
        let database = try GassiDatabase.defaultURL()
        let directory = database.deletingLastPathComponent()
            .appending(path: database.lastPathComponent + ".runtime", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: name + ".json")
    }
    static func load<T: Decodable>(_ type: T.Type, name: String) throws -> T? {
        let file = try url(name)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try JSONDecoder().decode(type, from: Data(contentsOf: file))
    }
    static func save<T: Encodable>(_ value: T, name: String) throws {
        try JSONEncoder().encode(value).write(to: url(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
