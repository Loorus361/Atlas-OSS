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
    /// Notiz schreiben (D7), optional mit Bereich.
    case note(PaperArea?)
    /// Notizen (D8), optional auf einen Bereich gefiltert.
    case notes(PaperArea?)
    /// Pflege erledigen mit Zeitpunkt und Notiz.
    case careCompletion(UUID)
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
        case .note(let area): "note-\(area?.rawValue ?? "")"
        case .notes(let area): "notes-\(area?.rawValue ?? "")"
        case .careCompletion(let id): "care-\(id)"
        case .walk(let id): "walk-\(id)"
        case .rating(let id): "rating-\(id)"
        case .sync: "sync"
        case .conflict(let id): "conflict-\(id)"
        }
    }

    @MainActor @ViewBuilder var content: some View {
        switch self {
        case .capture: DCaptureInterim()
        case .feeding: FeedingSheet()
        case .scheduledFeeding(let value): ScheduledFeedingSheet(value: value)
        case .mealCorrection(let meal): MealCorrectionSheet(meal: meal)
        case .medication: DMedicationInterim()
        case .doseCorrection(let dose): DoseCorrectionSheet(dose: dose)
        case .intake(let tracker): IntakeSheet(tracker: tracker, intake: nil)
        case .intakeCorrection(let intake): DIntakeCorrectionInterim(intake: intake)
        case .weighRosie: WeighSheet()
        case .weighPrivate: PrivateWeighSheet(entry: nil)
        case .note(let area): QuickNoteSheet(area: area?.noteArea)
        case .notes(let area): DNotesInterim(area: area)
        case .careCompletion(let id): DCareCompletionInterim(taskID: id)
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
