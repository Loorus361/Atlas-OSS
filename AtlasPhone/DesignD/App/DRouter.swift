#if ATLAS_BETA
import SwiftUI

// Ziele der Oberfläche D. Ziele ohne eigene Papier-Fassung öffnen vorerst die vorhandene Ansicht bzw. das vorhandene
// Blatt der bisherigen Oberfläche (Liste in docs/design/GESTALTUNG.md, Spalte „Beta“); spätere Scheiben ersetzen hier
// je Fall eine Zeile.

/// Navigationszustand von D: gepushte Seiten und das eine offene Blatt. Keine Fachdaten.
/// `NavigationPath`, weil übernommene Ansichten (Verlauf) eigene Ziele (Notiz-UUIDs) in denselben Stapel legen.
@MainActor @Observable
final class DNavigation {
    var path = NavigationPath()
    var sheet: DSheet?

    func push(_ route: DRoute) { path.append(route) }
    func present(_ sheet: DSheet) { self.sheet = sheet }
}

/// Gepushte Seiten.
enum DRoute: Hashable {
    /// Bereich Rosie (D4).
    case rosie
    /// Bereich Privat (D5).
    case privat
    /// Suche (D6).
    case search
    /// Ganzer Verlauf.
    case history
    /// Einstellungen für alle Bereiche (D10).
    case settings
    case reminders
    /// Pflegeaufgabe mit Erledigungen.
    case careTask(UUID)
    /// Einnahmen und Tracker (Routine, D11).
    case routines
    case rosieWeight
    case privateWeight
    /// Zuletzt gelöschte Notizen.
    case trash
    /// Gassi-Aufzeichnung dieses iPhones (Route, Startpunkt Zuhause).
    case gassiSettings
    /// Rhythmus einer Einnahme oder des eigenen Wiegens (D11) bzw. Richtzeiten der Mahlzeiten (DesignD/Routine/).
    case routine(DRoutineTarget)

    @MainActor @ViewBuilder var destination: some View {
        switch self {
        case .rosie: DRosieAreaInterim()
        case .privat: DPrivateAreaInterim()
        case .search: DSearchInterim()
        case .history: HistoryView()
        case .settings: DSettingsView()
        case .reminders: DRemindersInterim()
        case .careTask(let id): CareTaskDetail(taskID: id)
        case .routines: IntakesView()
        case .rosieWeight: WeightView()
        case .privateWeight: PrivateWeightView()
        case .trash: TrashView()
        case .gassiSettings: DGassiSettingsView()
        case .routine(let target): DRoutineView(target: target)
        }
    }
}

/// Blätter. An der ganzen Ansicht angebracht (DRootView), nie in Listenabschnitten.
enum DSheet: Identifiable {
    /// Erfassen: Auswahl über alle Bereiche (D2).
    case capture
    /// Fütterung eintragen (D17).
    case feeding
    case scheduledFeeding(ScheduledFeeding)
    case mealCorrection(MealEntry)
    /// Medikament geben.
    case medication
    case doseCorrection(MedicationAdministration)
    /// Einnahme erfassen (D13).
    case intake(PrivateTracker)
    case intakeCorrection(PrivateIntake)
    /// Wiegen Rosie (D14).
    case weighRosie
    case weighPrivate
    case weightCorrection(WeightEntry)
    case privateWeightCorrection(PrivateWeight)
    case privateTarget
    /// Tracker anlegen (`nil`) oder bearbeiten.
    case tracker(PrivateTracker?)
    /// Notiz schreiben (D7), optional mit Bereich.
    case note(PaperArea?)
    /// Notizen (D8), optional auf einen Bereich gefiltert.
    case notes(PaperArea?)
    /// Pflege erledigen mit Zeitpunkt und Notiz.
    case careCompletion(UUID)
    case careCompletionEdit(taskID: UUID, CareCompletion)
    /// Laufende oder beendete Runde (D18 bzw. Rundenblatt).
    case walk(UUID)
    /// Runde bewerten nach dem Beenden (D9).
    case rating(UUID)
    /// Abgleich (D15).
    case sync
    /// Konflikt einer Notiz (D16).
    case conflict(UUID)

    var id: String {
        switch self {
        case .capture: "capture"
        case .feeding: "feeding"
        case .scheduledFeeding(let value): "scheduled-\(value.id)"
        case .mealCorrection(let meal): "meal-\(meal.id)"
        case .medication: "medication"
        case .doseCorrection(let dose): "dose-\(dose.id)"
        case .intake(let tracker): "intake-\(tracker.id)"
        case .intakeCorrection(let intake): "intake-edit-\(intake.id)"
        case .weighRosie: "weigh-rosie"
        case .weighPrivate: "weigh-private"
        case .weightCorrection(let entry): "weight-\(entry.id)"
        case .privateWeightCorrection(let entry): "private-weight-\(entry.id)"
        case .privateTarget: "private-target"
        case .tracker(let tracker): "tracker-\(tracker?.id.uuidString ?? "new")"
        case .note(let area): "note-\(area?.rawValue ?? "")"
        case .notes(let area): "notes-\(area?.rawValue ?? "")"
        case .careCompletion(let id): "care-\(id)"
        case .careCompletionEdit(_, let completion): "care-edit-\(completion.id)"
        case .walk(let id): "walk-\(id)"
        case .rating(let id): "rating-\(id)"
        case .sync: "sync"
        case .conflict(let id): "conflict-\(id)"
        }
    }

    @MainActor @ViewBuilder var content: some View {
        switch self {
        case .capture: DCaptureView()
        case .feeding: DFeedingSheet()
        case .scheduledFeeding(let value): DScheduledFeedingSheet(value: value)
        case .mealCorrection(let meal): DMealCorrectionSheet(meal: meal)
        case .medication: DMedicationSheet()
        case .doseCorrection(let dose): DDoseCorrectionSheet(dose: dose)
        case .intake(let tracker): DIntakeSheet(tracker: tracker, intake: nil)
        case .intakeCorrection(let intake): DIntakeCorrection(intake: intake)
        case .weighRosie: DWeighSheet(entry: nil)
        case .weighPrivate: DPrivateWeighSheet(entry: nil)
        case .weightCorrection(let entry): DWeighSheet(entry: entry)
        case .privateWeightCorrection(let entry): DPrivateWeighSheet(entry: entry)
        case .privateTarget: DPrivateTargetSheet()
        case .tracker(let tracker): DTrackerSheet(editing: tracker)
        case .note(let area): DNoteSheet(area: area)
        case .notes(let area): DNotesInterim(area: area)
        case .careCompletion(let id): DCareCompletionSheet(taskID: id)
        case .careCompletionEdit(let taskID, let completion): DCareCompletionSheet(taskID: taskID, completion: completion)
        case .walk(let id): DWalkSheet(walkID: id)
        case .rating(let id): DRatingSheet(walkID: id)
        case .sync: SyncDetailView()
        case .conflict(let id): DConflictInterim(noteID: id)
        }
    }
}

extension PaperArea {
    /// Bereich der Notizen (gleiche Namen).
    var noteArea: NoteArea? { NoteArea(rawValue: rawValue) }
}
#endif
