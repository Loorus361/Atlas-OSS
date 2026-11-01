import Foundation
#if SWIFT_PACKAGE
@testable import AtlasNotesLogic
#endif

/// Notizen mit der Suche der Apps (Text oder `#Tag`); sichtbar sind dieselben Notizen wie in der Liste.
enum NotizenAbfragen {
    static let maxZeichen = 4000

    static func notizen(suche: String?, bereich: String?, limit: Int) throws -> JSON {
        let store = NotesStore(try NotesDatabase.openReadOnly(at: try Speicher.notizen.existingURL()))
        if let bereich, bereich != "ohne", NoteArea(rawValue: bereich) == nil {
            throw ToolError("„bereich“: rosie, arbeit, privat oder ohne.")
        }
        let matches = try store.visible().filter { note in
            (suche.map(note.matches) ?? true) && (bereich == nil || (bereich == "ohne" ? note.area == nil : note.area == bereich))
        }
        return [
            "treffer": matches.count,
            "notizen": matches.prefix(limit).map { note in [
                "id": note.id.uuidString,
                "text": note.body.count > maxZeichen ? String(note.body.prefix(maxZeichen)) + " […gekürzt]" : note.body,
                "link": orNull(note.url),
                "bereich": orNull(note.area.map { NoteArea(rawValue: $0)?.title ?? $0 }),
                "tags": note.tags,
                "erstellt": Berlin.time(note.createdAt),
                "geaendert": Berlin.time(note.updatedAt),
            ] as JSON },
            "stand": orNull(Speicher.notizen.stand),
        ]
    }
}
