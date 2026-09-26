import Foundation
import Observation

/// Verbindet Speicher, Abgleich und Oberfläche. Die Ansichten schreiben nur über dieses Modell.
@MainActor @Observable
final class NotesModel {
    private(set) var notes: [LocalNote] = []
    private(set) var loadError: String?
    let sync: SyncEngine
    private let store: NotesStore
    private var observation: Task<Void, Never>?

    init(store: NotesStore, sync: SyncEngine) {
        self.store = store
        self.sync = sync
        // Sofort lesen, damit beim Start nicht kurz „Keine Notizen“ erscheint.
        notes = (try? store.visible()) ?? []
        observation = Task { [weak self] in
            do {
                for try await notes in store.observeVisible() { self?.notes = notes }
            } catch {
                self?.loadError = error.localizedDescription
            }
        }
    }

    /// Öffnet die App ohne Speicher (z. B. wenn die Datenbank nicht geöffnet werden kann) nie stillschweigend leer.
    static func makeDefault() -> NotesModel {
        let store: NotesStore
        do {
            store = NotesStore(try NotesDatabase.openDefault())
        } catch {
            fatalError("Notizdatenbank konnte nicht geöffnet werden: \(error)")
        }
        return NotesModel(store: store, sync: SyncEngine(store: store))
    }

    func note(_ id: UUID) -> LocalNote? { notes.first { $0.id == id } ?? (try? store.note(id)) ?? nil }

    @discardableResult
    func create(_ body: String, area: NoteArea? = nil) -> UUID? {
        let id = try? store.create(body: body, area: area)
        sync.localChange()
        return id
    }

    /// Übernimmt Text aus einer Schreibfläche sofort in die Datenbank. So gibt es keinen ungespeicherten
    /// Zwischenstand, den eine Serveränderung oder Konfliktauflösung überholen könnte.
    func edit(_ id: UUID, text: String) {
        guard (try? store.storedBody(id)) != text else { return }
        try? store.update(id, body: text)
        sync.localChange()
    }

    /// Gespeicherter Text, falls er von außen (Abgleich, Konfliktauflösung) vom angezeigten abweicht.
    func externalBody(_ id: UUID, shown: String) -> String? {
        guard let stored = try? store.storedBody(id), stored != shown else { return nil }
        return stored
    }

    func setArea(_ id: UUID, _ area: NoteArea?) {
        try? store.setArea(id, area)
        sync.localChange()
    }

    func delete(_ id: UUID) {
        try? store.delete(id)
        sync.localChange()
    }

    func deleteIfEmpty(_ id: UUID) {
        try? store.deleteIfEmpty(id)
        sync.localChange()
    }

    func resolve(_ id: UUID, _ resolution: NoteMerge.Resolution) {
        try? store.resolve(id, resolution)
        sync.localChange()
    }
}

enum NoteDateFormat {
    /// Heute: Uhrzeit; gestern: „Gestern“; diese Woche: Wochentag; sonst Datum.
    static func short(_ date: Date, now: Date = .now) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if cal.isDateInYesterday(date) { return "Gestern" }
        if let days = cal.dateComponents([.day], from: date, to: now).day, days < 7 {
            return date.formatted(.dateTime.weekday(.wide))
        }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// Hinweis im Konfliktbalken, z. B. „Auch von ChatGPT geändert“.
    static func conflictTitle(_ other: ServerNote) -> String {
        let deleted = other.deletedAt != nil
        if let source = source(other.updatedBy) {
            return deleted ? "Von \(source) gelöscht" : "Auch von \(source) geändert"
        }
        return deleted ? "Auf einem anderen Gerät gelöscht" : "Auch auf einem anderen Gerät geändert"
    }

    static func source(_ updatedBy: String?) -> String? {
        switch updatedBy {
        case "chatgpt": "ChatGPT"
        case "iphone": "iPhone"
        case "mac": "Mac"
        // Der Server unterscheidet nur App und ChatGPT; eigene Geräte werden nicht extra genannt.
        case nil, "", "app": nil
        case let other?: other
        }
    }
}
