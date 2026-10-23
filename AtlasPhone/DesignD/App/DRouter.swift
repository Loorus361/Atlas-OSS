import SwiftUI

// Ziele der Oberfläche D. Alle Seiten und Blätter haben eine Papier-Fassung; Ausnahme ist der Vollbild-Editor der
// Routenkorrektur (aus dem Rundenblatt). Neue Ziele: ein Fall im Enum plus eine Zeile im Switch.

/// Navigationszustand von D: gepushte Seiten und das eine offene Blatt. Keine Fachdaten.
@MainActor @Observable
final class DNavigation {
    var path = NavigationPath()
    var sheet: DSheet?
    /// Seiten mit eigener Fläche unten (Suchfeld, „Sichern“, Textbearbeitung) blenden die Leiste aus; sie läge sonst
    /// darüber. Zähler statt Schalter, weil beim Wechsel zwischen zwei solchen Seiten die Reihenfolge von Erscheinen
    /// und Verschwinden nicht feststeht.
    private(set) var bottomBarHiders = 0
    var hidesBottomBar: Bool { bottomBarHiders > 0 }
    func hideBottomBar(_ hide: Bool) { bottomBarHiders = max(0, bottomBarHiders + (hide ? 1 : -1)) }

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
    /// Ganzer Verlauf mit gemerktem Bereichsfilter.
    case history
    /// Verlauf eines Bereichs (fester Bereich, z. B. aus Bereich Rosie), optional mit vorgewählter Eintragsart (#105).
    case areaHistory(PaperArea, kind: DHistoryKindFilter? = nil)
    /// Einstellungen für alle Bereiche (D10).
    case settings
    case reminders
    /// Pflegeaufgabe mit Erledigungen.
    case careTask(UUID)
    /// Eine Einnahme (Tracker) mit Rhythmus, Einstellungen und Einträgen.
    case tracker(UUID)
    case rosieWeight
    case privateWeight
    /// Zuletzt gelöschte Notizen.
    case trash
    /// Gassi-Aufzeichnung dieses iPhones (Route, Startpunkt Zuhause).
    case gassiSettings
    /// Fütterungen des Futtertags (Bereich Rosie).
    case feedingDay
    /// Medikamente des Tages (Bereich Rosie).
    case medications
    /// Pflegeaufgaben (Bereich Rosie).
    case careTasks
    /// Notizen (D8), optional auf einen Bereich gefiltert.
    case notes(PaperArea?)
    /// Eine Notiz bearbeiten.
    case note(UUID)
    /// Abgleich (D15).
    case sync
    /// Rhythmus einer Einnahme oder des eigenen Wiegens (D11) bzw. Richtzeiten der Mahlzeiten (DesignD/Routine/).
    case routine(DRoutineTarget)
    /// Bereich Gesundheit (#82) mit Rechnung, Einreichungen und Bescheiden sowie Beitragsrückerstattung.
    case health
    case healthInvoice(UUID)
    case healthRecords
    case healthBonus

    @MainActor @ViewBuilder var destination: some View {
        switch self {
        case .rosie: DRosieAreaView()
        case .privat: DPrivateAreaView()
        case .search: DSearchView()
        case .history: DHistoryView(fixedArea: nil)
        case .areaHistory(let area, let kind): DHistoryView(fixedArea: area, initialKind: kind)
        case .settings: DSettingsView()
        case .reminders: DRemindersView()
        case .careTask(let id): DCareTaskView(taskID: id)
        case .tracker(let id): DTrackerView(trackerID: id)
        case .rosieWeight: DRosieWeightView()
        case .privateWeight: DPrivateWeightView()
        case .trash: DTrashView()
        case .gassiSettings: DGassiSettingsView()
        case .feedingDay: DFeedingDayView()
        case .medications: DMedicationsView()
        case .careTasks: DCareTasksView()
        case .notes(let area): DNotesView(area: area)
        case .note(let id): DNoteEditorView(id: id)
        case .sync: DSyncView()
        case .routine(let target): DRoutineView(target: target)
        case .health: DHealthAreaView()
        case .healthInvoice(let id): DHealthInvoiceView(invoiceID: id)
        case .healthRecords: DHealthRecordsView()
        case .healthBonus: DHealthBonusView()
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
    /// Pflege erledigen mit Zeitpunkt und Notiz.
    case careCompletion(UUID)
    case careCompletionEdit(taskID: UUID, CareCompletion)
    /// Laufende oder beendete Runde (D18 bzw. Rundenblatt).
    case walk(UUID)
    /// Runde bewerten nach dem Beenden (D9).
    case rating(UUID)
    /// Runde nachtragen (Issue #62).
    case manualWalk
    /// Konflikt einer Notiz (D16).
    case conflict(UUID)
    /// Rechnung erfassen (optional mit Scan) oder bearbeiten.
    case healthInvoice(HealthInvoice?, scan: Bool)
    /// Einreichung anlegen (Kostenträger und Rechnungen vorgewählt) oder bearbeiten.
    case healthSubmission(payer: HealthPayer?, invoiceIDs: [UUID], editing: HealthSubmission? = nil)
    /// Bescheid erfassen (alles wie erwartet vorbefüllt) oder bearbeiten.
    case healthDecision(payer: HealthPayer?, invoiceIDs: [UUID], editing: HealthDecision?)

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
        case .careCompletion(let id): "care-\(id)"
        case .careCompletionEdit(_, let completion): "care-edit-\(completion.id)"
        case .walk(let id): "walk-\(id)"
        case .rating(let id): "rating-\(id)"
        case .manualWalk: "manual-walk"
        case .conflict(let id): "conflict-\(id)"
        case .healthInvoice(let invoice, let scan): "health-invoice-\(invoice?.id.uuidString ?? "new")-\(scan)"
        case .healthSubmission(let payer, let ids, let editing):
            "health-submission-\(editing?.id.uuidString ?? "new")-\(payer?.rawValue ?? "")-\(ids.map(\.uuidString).joined())"
        case .healthDecision(let payer, let ids, let editing):
            "health-decision-\(editing?.id.uuidString ?? "new")-\(payer?.rawValue ?? "")-\(ids.map(\.uuidString).joined())"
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
        case .careCompletion(let id): DCareCompletionSheet(taskID: id)
        case .careCompletionEdit(let taskID, let completion): DCareCompletionSheet(taskID: taskID, completion: completion)
        case .walk(let id): DWalkSheet(walkID: id)
        case .rating(let id): DRatingSheet(walkID: id)
        case .manualWalk: DManualWalkSheet()
        case .conflict(let id): DConflictView(noteID: id)
        case .healthInvoice(let invoice, let scan): DHealthInvoiceSheet(editing: invoice, scan: scan)
        case .healthSubmission(let payer, let ids, let editing): DHealthSubmissionSheet(payer: payer, invoiceIDs: ids, editing: editing)
        case .healthDecision(let payer, let ids, let editing): DHealthDecisionSheet(payer: payer, invoiceIDs: ids, editing: editing)
        }
    }
}

extension View {
    /// Blendet die Leiste unten aus, solange diese Seite sichtbar ist (siehe `DNavigation.hidesBottomBar`).
    func dHidesBottomBar() -> some View { modifier(DHidesBottomBar()) }

    /// Hält unter scrollbarem Inhalt Platz für die Leiste frei. Die Leiste liegt als Einschub an der NavigationStack;
    /// Listen der Unterseiten berücksichtigen diesen Einschub nicht, ihr letzter Eintrag läge sonst darunter.
    func dBottomBarClearance() -> some View { modifier(DBottomBarClearance()) }
}

private struct DBottomBarClearance: ViewModifier {
    @Environment(DNavigation.self) private var nav
    /// Höhe der Leiste über dem unteren Sicherheitsbereich (58 pt Knöpfe plus Abstand) und etwas Luft.
    static let height: CGFloat = 76
    func body(content: Content) -> some View {
        content.contentMargins(.bottom, nav.hidesBottomBar ? 0 : Self.height, for: .scrollContent)
    }
}

private struct DHidesBottomBar: ViewModifier {
    @Environment(DNavigation.self) private var nav
    func body(content: Content) -> some View {
        content
            .onAppear { nav.hideBottomBar(true) }
            .onDisappear { nav.hideBottomBar(false) }
    }
}

extension PaperArea {
    /// Bereich der Notizen (gleiche Namen).
    var noteArea: NoteArea? { NoteArea(rawValue: rawValue) }
}
