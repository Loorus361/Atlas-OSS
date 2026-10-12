import Foundation
import Observation
#if canImport(AtlasRhythmLogic)
import AtlasRhythmLogic
#endif

@MainActor @Observable
final class PrivateModel {
    let store: PrivateStore?
    private(set) var loadError: String?
    private(set) var today: String
    private(set) var trackers: [PrivateTracker] = []
    private(set) var intakes: [PrivateIntake] = []
    private(set) var weights: [PrivateWeight] = []
    private(set) var targets: [PrivateWeightTarget] = []
    /// Nur auf diesem Gerät gespeicherte Rhythmen (nicht abgeglichen).
    private(set) var routines: [PrivateRoutineSubject: PrivateRoutine] = [:]
    private var incompleteIntakes = false
    private var incompleteWeights = false
    var onCommit: (() -> Void)?
    /// Jede Änderung des lokalen Stands (eigene Einträge, Abgleich, Rhythmus, Tageswechsel), z. B. für Erinnerungen.
    @ObservationIgnored var onStateChange: (() -> Void)?
    /// Sachlicher Hinweis für die Oberfläche, z. B. eine vom Server abgelehnte Änderung (iPhone-Meldung).
    var notice: String?
    @ObservationIgnored private var observation: Task<Void, Never>?

    init(store: PrivateStore?, loadError: String? = nil, now: Date = .now) {
        self.store = store; self.loadError = loadError; today = PrivateDay.string(now)
        guard let store else { return }
        do { apply(try store.snapshot()) } catch { self.loadError = error.localizedDescription }
        observation = Task { [weak self] in
            do {
                for try await snapshot in store.observe() {
                    guard !Task.isCancelled else { return }
                    self?.apply(snapshot)
                }
            } catch { self?.loadError = error.localizedDescription }
        }
    }
    deinit { observation?.cancel() }

    static func makeDefault() -> PrivateModel {
        do { return try PrivateModel(store: PrivateStore(PrivateDatabase.open(at: PrivateDatabase.defaultURL()))) }
        catch { return PrivateModel(store: nil, loadError: error.localizedDescription) }
    }
    var activeTrackers: [PrivateTracker] { trackers.filter { $0.archivedAt == nil } }
    var currentTarget: PrivateWeightTarget? { PrivateDerivation.target(on: today, targets: targets) }
    var latestWeight: PrivateWeight? { weights.first }
    func tracker(_ id: UUID) -> PrivateTracker? { trackers.first { $0.id == id } }
    func intakes(for trackerID: UUID) -> [PrivateIntake] { intakes.filter { $0.trackerID == trackerID } }
    func todayIntakes(for trackerID: UUID) -> [PrivateIntake] { intakes(for: trackerID).filter { $0.day == today } }

    private func apply(_ snapshot: PrivateSnapshot) {
        trackers = snapshot.trackers.sorted {
            if ($0.archivedAt == nil) != ($1.archivedAt == nil) { return $0.archivedAt == nil }
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
        }
        intakes = snapshot.intakes.sorted { ($0.takenAt, $0.id.uuidString) > ($1.takenAt, $1.id.uuidString) }
        weights = snapshot.weights.sorted { ($0.measuredAt, $0.id.uuidString) > ($1.measuredAt, $1.id.uuidString) }
        routines = snapshot.routines
        incompleteIntakes = snapshot.incompleteIntakes
        incompleteWeights = snapshot.incompleteWeights
        targets = snapshot.targets.sorted { ($0.validFrom, $0.id.uuidString) > ($1.validFrom, $1.id.uuidString) }
        loadError = snapshot.errors.isEmpty ? nil : snapshot.errors.joined(separator: "\n")
        onStateChange?()
    }
    func routine(for subject: PrivateRoutineSubject) -> PrivateRoutine? { routines[subject] }
    /// Fälligkeit eines Rhythmus gegenüber heute; `nil` ohne Rhythmus oder wenn sie unbekannt ist
    /// (`routineDueUnknown`).
    func routineDue(for subject: PrivateRoutineSubject) -> PrivateRoutineDue? {
        guard let routine = routines[subject], !historyIncomplete(subject) else { return nil }
        return try? PrivateRoutineDerivation.due(routine, lastDay: PrivateRoutineDerivation.lastDay(subject, intakes: intakes, weights: weights),
                                                today: today)
    }
    /// Rhythmus vorhanden, Fälligkeit aber unbekannt: Einträge fehlen in diesem Stand (unlesbar oder vom Server
    /// zurückgehalten) oder die Regel lässt sich nicht berechnen. Fehlend ist nicht „nicht fällig“.
    func routineDueUnknown(for subject: PrivateRoutineSubject) -> Bool {
        routines[subject] != nil && routineDue(for: subject) == nil
    }
    /// Einträge fehlen in diesem Stand (unlesbar oder vom Server zurückgehalten): Fälligkeit nicht sicher bestimmbar.
    func historyIncomplete(_ subject: PrivateRoutineSubject) -> Bool {
        switch subject {
        case .tracker: incompleteIntakes
        case .weight: incompleteWeights
        }
    }
    /// Nur lokal: kein `onCommit`, weil nichts abzugleichen ist.
    func setRhythm(_ rhythm: Rhythm?, for subject: PrivateRoutineSubject) throws {
        guard let store else { throw PrivateError.invalid(loadError ?? "Privatspeicher nicht verfügbar.") }
        try store.setRhythm(rhythm, for: subject, today: PrivateDay.string(.now))
        do { apply(try store.snapshot()) } catch { loadError = error.localizedDescription }
    }
    func refreshDay(now: Date = .now) {
        today = PrivateDay.string(now)
        onStateChange?()
        guard let store else { return }
        do { apply(try store.snapshot()) } catch { loadError = error.localizedDescription }
    }
    private func commit<T>(_ action: (PrivateStore) throws -> T) throws -> T {
        guard let store else { throw PrivateError.invalid(loadError ?? "Privatspeicher nicht verfügbar.") }
        let result = try action(store)
        onCommit?()
        do { apply(try store.snapshot()) } catch { loadError = error.localizedDescription }
        return result
    }
    func saveTracker(_ tracker: PrivateTracker, basedOn: PrivateTracker? = nil) throws {
        try commit { try $0.saveTracker(tracker, basedOn: basedOn) }
    }
    func setArchived(_ id: UUID, archived: Bool) throws { try commit { try $0.setArchived(id, archived: archived) } }
    func deleteTracker(_ id: UUID) throws { try commit { try $0.deleteTracker(id) } }
    @discardableResult
    func recordIntake(trackerID: UUID, at date: Date = .now, amount: Decimal?, expectedUnit: String?? = nil,
                      note: String? = nil) throws -> UUID {
        try commit { try $0.recordIntake(trackerID: trackerID, at: date, amount: amount, expectedUnit: expectedUnit, note: note) }
    }
    func editIntake(_ id: UUID, at date: Date, amount: Decimal?, note: String?) throws {
        try commit { try $0.editIntake(id, at: date, amount: amount, note: note) }
    }
    func deleteIntake(_ id: UUID) throws { try commit { try $0.deleteIntake(id) } }
    @discardableResult
    func recordWeight(at date: Date = .now, kg: Decimal, note: String? = nil) throws -> UUID {
        try commit { try $0.recordWeight(at: date, kg: kg, note: note) }
    }
    func editWeight(_ id: UUID, at date: Date, kg: Decimal, note: String?) throws {
        try commit { try $0.editWeight(id, at: date, kg: kg, note: note) }
    }
    func deleteWeight(_ id: UUID) throws { try commit { try $0.deleteWeight(id) } }
    @discardableResult
    func setTarget(kg: Decimal, validFrom: String, note: String? = nil) throws -> UUID {
        try commit { try $0.setTarget(kg: kg, validFrom: validFrom, note: note) }
    }
    func deleteTarget(_ id: UUID) throws { try commit { try $0.deleteTarget(id) } }
}
