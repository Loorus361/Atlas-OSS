#if ATLAS_BETA
import SwiftUI

// Übergangsansichten von D: Sie verbinden Ziele, die noch keine Papier-Fassung haben, mit den vorhandenen Ansichten
// und Blättern der bisherigen Oberfläche, damit keine Funktion fehlt. Jede spätere Scheibe ersetzt ihren Teil
// (Bereiche D4/D5, Suche D6, Erinnerungen, Abgleich D15/D16) und löscht ihn hier.

/// Bereich Rosie (bis D4): bisherige Rosie-Seite; „Fütterung eintragen“ öffnet das Blatt von D.
struct DRosieAreaInterim: View {
    @Environment(DNavigation.self) private var nav
    var body: some View {
        RosieView(feeding: Binding(get: { nav.sheet?.id == DSheet.feeding.id },
                                   set: { open in
                                       if open { nav.present(.feeding) } else if nav.sheet?.id == DSheet.feeding.id { nav.sheet = nil }
                                   }))
    }
}

/// Bereich Privat (bis D5): bisheriger Abschnitt „Privat“ mit Einnahmen, Gewicht und Verwaltung.
struct DPrivateAreaInterim: View {
    @State private var recording: PrivateTracker?
    var body: some View {
        List { PrivateTodaySection(recording: $recording) }
            .privateRecordingSheet($recording)
            .navigationTitle("Privat")
    }
}

/// Suche (bis D6): ganzer Verlauf, Notizen über den Knopf oben.
struct DSearchInterim: View {
    @Environment(DNavigation.self) private var nav
    var body: some View {
        HistoryView()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Notizen", systemImage: "note.text") { nav.present(.notes(nil)) }
                }
            }
    }
}

/// Erinnerungen (bis zur Papier-Fassung): bisheriger Abschnitt aus dem Rosie-Tab.
struct DRemindersInterim: View {
    var body: some View {
        List { RosieReminderSection() }
            .navigationTitle("Erinnerungen")
    }
}

/// Notizen (bis D8): bisherige Notizliste; mit Bereich wird ihr Filter auf diesen Bereich gesetzt.
struct DNotesInterim: View {
    let area: PaperArea?
    var body: some View {
        NotesListView()
            .onAppear {
                if let area = area?.noteArea { UserDefaults.standard.set(area.rawValue, forKey: "notes.areaFilter") }
            }
    }
}

struct DConflictInterim: View {
    @Environment(NotesModel.self) private var notes
    let noteID: UUID
    var body: some View {
        if let note = notes.note(noteID), note.conflict != nil {
            ConflictView(note: note)
        } else {
            ContentUnavailableView("Kein Konflikt", systemImage: "checkmark.circle")
        }
    }
}
#endif
