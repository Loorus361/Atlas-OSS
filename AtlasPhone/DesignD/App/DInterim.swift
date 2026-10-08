#if ATLAS_BETA
import SwiftUI

// Übergangsansichten von D: Sie verbinden Ziele, die noch keine Papier-Fassung haben, mit den vorhandenen Ansichten
// und Blättern der bisherigen Oberfläche, damit keine Funktion fehlt. Jede spätere Scheibe ersetzt ihren Teil
// (Erfassen D2, Medikament, Bereiche D4/D5, Suche D6, Erinnerungen, Abgleich D15/D16) und löscht ihn hier.

/// Erfassen (bis D2): Auswahl über alle Bereiche, danach das vorhandene Blatt.
struct DCaptureInterim: View {
    @Environment(DNavigation.self) private var nav
    @Environment(CareModel.self) private var care
    @Environment(PrivateModel.self) private var personal
    @Environment(\.dismiss) private var dismiss
    @AppStorage(DAreaOrder.storageKey) private var orderRaw = DAreaOrder.defaultValue

    var body: some View {
        NavigationStack {
            List {
                ForEach(DAreaOrder.decode(orderRaw)) { area in
                    switch area {
                    case .rosie: rosie
                    case .privat: privat
                    case .arbeit: EmptyView()
                    }
                }
                Section("Notiz") {
                    choice("Notiz oder Link", "square.and.pencil", .note(nil))
                }
            }
            .navigationTitle("Erfassen").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
    }

    @ViewBuilder private var rosie: some View {
        Section("Rosie") {
            choice("Fütterung", "fork.knife", .feeding)
            choice("Medikament", "pills", .medication)
            choice("Wiegen", "scalemass", .weighRosie)
            ForEach(care.tasks.filter { $0.status != .paused && !$0.task.recordsWeight }) { state in
                choice(state.task.title, "checkmark.circle", .careCompletion(state.id))
            }
            choice("Notiz", "note.text", .note(.rosie))
        }
    }

    @ViewBuilder private var privat: some View {
        Section("Privat") {
            ForEach(personal.activeTrackers) { tracker in
                choice(tracker.title, "plus.circle", .intake(tracker))
            }
            choice("Wiegen", "scalemass", .weighPrivate)
            choice("Notiz", "note.text", .note(.privat))
        }
    }

    /// Ersetzt dieses Blatt durch das gewählte.
    private func choice(_ title: String, _ symbol: String, _ sheet: DSheet) -> some View {
        Button { nav.present(sheet) } label: {
            Label(title, systemImage: symbol).foregroundStyle(Paper.ink)
        }
    }
}

/// Medikament geben (bis zur Papier-Fassung): Einnahmezeiten des Tages zum Abhaken und Korrigieren.
struct DMedicationInterim: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if rosie.todaySchedules.isEmpty { Text("Heute keine Einnahmezeiten").foregroundStyle(.secondary) }
                    MedList()
                } footer: {
                    Text("Einnahmezeiten werden am Mac eingerichtet.")
                }
            }
            .navigationTitle("Medikament").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig", systemImage: "checkmark") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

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

struct DIntakeCorrectionInterim: View {
    @Environment(PrivateModel.self) private var personal
    let intake: PrivateIntake
    var body: some View {
        if let tracker = personal.tracker(intake.trackerID) {
            IntakeSheet(tracker: tracker, intake: intake)
        } else {
            ContentUnavailableView("Tracker nicht vorhanden", systemImage: "list.bullet")
        }
    }
}

struct DCareCompletionInterim: View {
    @Environment(CareModel.self) private var care
    let taskID: UUID
    var body: some View {
        if let state = care.tasks.first(where: { $0.id == taskID }) {
            CompletionSheet(task: state.task, completion: nil)
        } else {
            ContentUnavailableView("Aufgabe nicht vorhanden", systemImage: "sparkles")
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
