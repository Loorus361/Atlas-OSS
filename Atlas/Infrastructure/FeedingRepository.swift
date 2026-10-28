import Foundation

struct FeedingDocument: Codable {
    var schemaVersion = 2
    var revision = 0
    var sourceArchive: Data?
    var plans: [FeedingPlan] = []
    var days: [String: FeedingSnapshot] = [:]
    var schedules: [MedicationSchedule] = []
    var administrations: [MedicationAdministration] = []

    /// `fromSync`: Abgeglichene Daten dürfen Zustände enthalten, die ein einzelnes Gerät nie erzeugt:
    /// dieselbe Gabe von zwei Geräten (angezeigt über `DuplicateCheck`) oder eine Gabe zu einer anderswo
    /// gelöschten bzw. nicht lesbaren Einnahmezeit (die Gabe trägt Name, Menge und Tageszeit selbst).
    /// Beides darf Öffnen, Speichern und Sichern nicht blockieren.
    func validate(fromSync: Bool = false) throws {
        guard (1...2).contains(schemaVersion) else { throw FeedingFailure.invalid("Dieser Datenstand benötigt eine neuere Atlas-Version.") }
        if let sourceArchive { _ = try WebFeedingArchive(data: sourceArchive) }
        for plan in plans { try plan.validate() }
        for (key, day) in days {
            try day.plan.validate()
            let ids = day.completed.map(\.id) + day.open.map(\.id)
            guard DayKey.date(key) != nil, Set(ids).count == ids.count else { throw FeedingFailure.invalid("Ungültiger Tagesstand.") }
            for meal in day.completed {
                guard !meal.portions.isEmpty, meal.portions.allSatisfy({ $0.grams.isFinite && $0.grams >= 0 && $0.grams <= 2000 && $0.food.kcalPer100g.isFinite && $0.food.kcalPer100g > 0 }),
                      meal.waterGrams.map({ $0.isFinite && $0 > 0 && $0 <= 2000 }) ?? true,
                      let date = meal.recordedAt, FeedingDayBoundary.allows(day: key, for: date) else { throw FeedingFailure.invalid("Ungültiger Mahlzeitenstand.") }
            }
        }
        for schedule in schedules { try schedule.validate() }
        guard Set(schedules.map(\.id)).count == schedules.count,
              Set(administrations.map(\.id)).count == administrations.count else { throw FeedingFailure.invalid("Doppelte Medikamenten-IDs.") }
        var given = Set<String>()
        for dose in administrations {
            guard DayKey.string(dose.givenAt) == dose.day,
                  !dose.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !dose.amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !dose.unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw FeedingFailure.invalid("Ungültige Medikamentengabe.")
            }
            if let scheduleID = dose.scheduleID {
                guard fromSync || schedules.contains(where: { $0.id == scheduleID }), dose.slot != nil else {
                    throw FeedingFailure.invalid("Die Einnahmezeit zu einer Gabe fehlt.")
                }
                if !fromSync, dose.voidedAt == nil, !given.insert("\(scheduleID)/\(dose.day)").inserted {
                    throw FeedingFailure.invalid("Doppelte Medikamentengabe.")
                }
            } else {
                guard schemaVersion >= 2, dose.slot == nil, let id = dose.medicationID, !id.isEmpty else {
                    throw FeedingFailure.invalid("Ungültige einzelne Medikamentengabe.")
                }
            }
        }
    }
}

protocol FeedingRepository {
    func load() throws -> FeedingDocument?
    func save(_ document: FeedingDocument) throws
    /// Vollständiger gespeicherter Stand für Sicherungen, falls er mehr enthält als das sichtbare Dokument.
    func backupDocument() throws -> FeedingDocument?
}

extension FeedingRepository {
    func backupDocument() throws -> FeedingDocument? { nil }
}

struct FileFeedingRepository: FeedingRepository {
    let url: URL
    static var standard: Self {
        // UI verification can use a completely separate store without touching user data.
        if let path = ProcessInfo.processInfo.environment["ATLAS_TEST_STORE"] { return Self(url: URL(fileURLWithPath: path)) }
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Self(url: root.appendingPathComponent("Atlas/feeding-v1.json"))
    }
    func load() throws -> FeedingDocument? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Self.decode(Data(contentsOf: url))
    }
    static func decode(_ data: Data, fromSync: Bool = false) throws -> FeedingDocument {
        guard data.count <= 60_000_000, let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(root.keys).isSubset(of: ["schemaVersion", "revision", "sourceArchive", "plans", "days", "schedules", "administrations"]) else {
            throw FeedingFailure.invalid("Unbekannte Erweiterungen im Atlas-Datenstand. Die Datei bleibt unverändert.")
        }
        let result = try JSONDecoder().decode(FeedingDocument.self, from: data)
        try result.validate(fromSync: fromSync)
        let known = try JSONSerialization.jsonObject(with: JSONEncoder().encode(result))
        guard Self.containsOnlyKnownFields(root, known: known) else {
            throw FeedingFailure.invalid("Unbekannte Erweiterungen im Datenstand. Die Datei bleibt unverändert.")
        }
        return result
    }
    private static func containsOnlyKnownFields(_ source: Any, known: Any) -> Bool {
        if let source = source as? [String: Any], let known = known as? [String: Any] {
            return source.allSatisfy { key, value in
                guard let target = known[key] else { return false }
                return containsOnlyKnownFields(value, known: target)
            }
        }
        if let source = source as? [Any], let known = known as? [Any] {
            return source.count == known.count && zip(source, known).allSatisfy { containsOnlyKnownFields($0, known: $1) }
        }
        return true
    }
    static func encode(_ document: FeedingDocument, fromSync: Bool = false) throws -> Data {
        try document.validate(fromSync: fromSync)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try encoder.encode(document)
    }
    func save(_ document: FeedingDocument) throws {
        let data = try Self.encode(document)
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.deletingLastPathComponent().path)
        if fm.fileExists(atPath: url.path) {
            // Retain the previous bytes even when they cannot be decoded.
            let previous = try Data(contentsOf: url)
            let versionBackup = url.appendingPathExtension("schema-1-backup")
            if document.schemaVersion == 2,
               let root = try? JSONSerialization.jsonObject(with: previous) as? [String: Any],
               root["schemaVersion"] as? Int == 1,
               !fm.fileExists(atPath: versionBackup.path) {
                // Keep the pre-upgrade bytes beyond the rotating previous-write backup.
                try previous.write(to: versionBackup, options: .atomic)
                try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: versionBackup.path)
            }
            try previous.write(to: url.appendingPathExtension("previous"), options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.appendingPathExtension("previous").path)
        }
        try data.write(to: url, options: .atomic)
        // The enclosing directory is already private; a metadata failure after the
        // atomic replacement must not report an actually saved meal as unsaved.
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
