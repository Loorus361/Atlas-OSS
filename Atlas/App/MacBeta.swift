import Foundation

/// Atlas Beta am Mac (Issue #12/#102): eigene Daten unter „Application Support/Atlas Beta“ und Abgleich über die
/// iCloud-Entwicklungsumgebung. Die Beta öffnet nie die echten Daten: Ohne eigenen Prüfspeicher setzt sie
/// `ATLAS_TEST_STORE` auf ihren Ordner, bevor irgendein Speicher geöffnet wird.
enum MacBeta {
    static let isBeta = (Bundle.main.infoDictionary?["AtlasIsBeta"] as? String) == "YES"

    static func configure() {
        guard isBeta else { return }
        if let existing = ProcessInfo.processInfo.environment["ATLAS_TEST_STORE"], !existing.isEmpty { return }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Atlas Beta", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            fatalError("Atlas Beta: Datenordner nicht anlegbar (\(error)); ohne ihn würden die echten Daten geöffnet.")
        }
        setenv("ATLAS_TEST_STORE", dir.appending(path: "atlas").path, 1)
    }
}
