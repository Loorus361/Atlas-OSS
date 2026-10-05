import CryptoKit
import Foundation

/// Erinnerungseinstellungen bleiben lokal auf dem Gerät (UserDefaults) und werden nicht abgeglichen:
/// Zustellung ist Sache des jeweiligen Geräts. Prüfinstanzen erhalten eine eigene Ablage und einen eigenen
/// Kennungsbereich für Meldungen, damit sie weder Einstellungen noch geplante Meldungen des normalen Stands berühren.
struct ReminderSettingsStore: Sendable {
    /// Anfang der Kennungen geplanter Meldungen dieser Instanz.
    let namespace: String
    /// `true` für eine Prüfinstanz (eigener Datenstand über Umgebungsvariable).
    let isCheckInstance: Bool
    private let suiteName: String?

    /// `checkStore`: Pfad des Prüfdatenstands (z. B. `ATLAS_ROSIE_STORE`), sonst `nil`.
    init(checkStore: String?) {
        if let checkStore, !checkStore.isEmpty {
            let token = SHA256.hash(data: Data(checkStore.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
            namespace = "atlas.check-\(token).reminder."
            suiteName = "AtlasReminders.Check.\(token)"
            isCheckInstance = true
        } else {
            namespace = "atlas.reminder."
            suiteName = nil
            isCheckInstance = false
        }
    }

    private var defaults: UserDefaults { suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    func load<Value: Decodable>(_ type: Value.Type, key: String) -> Value? {
        guard let data = defaults.data(forKey: "reminders." + key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    func save<Value: Encodable>(_ value: Value, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: "reminders." + key)
    }
}
