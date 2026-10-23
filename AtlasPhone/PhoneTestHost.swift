import Foundation

/// Testlauf (`AtlasPhoneTests`, die App ist Wirt): Die App startet mit, darf dabei aber weder die Daten des Geräts
/// öffnen noch abgleichen. Vor dem ersten Speicherzugriff zeigen alle Speicher auf einen leeren Ordner im temporären
/// Verzeichnis und der Abgleich verhält sich wie ohne Netz (wie die Prüfwege in docs/ENTWICKLUNG.md).
enum PhoneTestHost {
    static let isRunning = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    static func configure() {
        guard isRunning else { return }
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "atlas-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            fatalError("Testlauf: Prüfordner nicht anlegbar (\(error)); ohne ihn würden die Gerätedaten geöffnet.")
        }
        // Eigene Pfade je Bereich hätten Vorrang vor ATLAS_TEST_STORE und könnten auf echte Dateien zeigen.
        for key in ProcessInfo.processInfo.environment.keys where key.hasPrefix("ATLAS_") && key.hasSuffix("_STORE") {
            unsetenv(key)
        }
        let base = dir.appending(path: "atlas").path
        setenv("ATLAS_TEST_STORE", base, 1)
        // Gassi trennt damit auch seine Geräteeinstellungen (Route, Zuhause) vom normalen Stand.
        setenv("ATLAS_GASSI_STORE", base + ".gassi.sqlite", 1)
        setenv("ATLAS_NOTES_OFFLINE", "1", 1)
    }
}
