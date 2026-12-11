import Foundation
import Observation

@MainActor @Observable
final class CareModel {
    let store: CareStore?
    private(set) var loadError: String?
    private(set) var today: String
    private(set) var tasks: [CareTaskState] = []
    private(set) var recentCompletions: [CareCompletion] = []
    private(set) var weights: [WeightEntry] = []
    private(set) var targets: [WeightTarget] = []
    var onCommit: (() -> Void)?
    /// Sachlicher Hinweis für die Oberfläche, z. B. eine beim Abgleich abgelehnte Änderung (iPhone-Meldung).
    var notice: String?
    @ObservationIgnored private var observation: Task<Void, Never>?

    init(store: CareStore?, loadError: String? = nil, now: Date = .now) {
        self.store = store; self.loadError = loadError; today = CareDay.string(now)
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

    static func makeDefault() -> CareModel {
        do { return try CareModel(store: CareStore(CareDatabase.open(at: CareDatabase.defaultURL()))) }
        catch { return CareModel(store: nil, loadError: error.localizedDescription) }
    }
    var currentTarget: WeightTarget? { CareDerivation.target(on: today, targets: targets) }
    var latestWeight: WeightEntry? { weights.first }
    func history(for taskID: UUID) -> [CareCompletion] { recentCompletions.filter { $0.taskID == taskID } }
    /// Heute schon erledigt (auch über ein Gewicht).
    func doneToday(_ taskID: UUID) -> CareCompletion? { history(for: taskID).first { $0.day == today } }

    private func apply(_ snapshot: CareSnapshot) {
        var errors = snapshot.taskErrors
        var states: [CareTaskState] = []
        for task in snapshot.tasks {
            do { states.append(try CareDerivation.state(task, completions: snapshot.completions, today: today)) }
            catch { errors.append("Aufgabe \(task.id): \(error.localizedDescription)") }
        }
        tasks = states.sorted {
            if $0.status.rank != $1.status.rank { return $0.status.rank < $1.status.rank }
            return ($0.dueDay ?? "", $0.task.title, $0.id.uuidString) < ($1.dueDay ?? "", $1.task.title, $1.id.uuidString)
        }
        recentCompletions = snapshot.completions.sorted { ($0.doneAt, $0.id.uuidString) > ($1.doneAt, $1.id.uuidString) }
        weights = snapshot.weights.sorted { ($0.measuredAt, $0.id.uuidString) > ($1.measuredAt, $1.id.uuidString) }
        targets = snapshot.targets.sorted { ($0.validFrom, $0.id.uuidString) > ($1.validFrom, $1.id.uuidString) }
        loadError = errors.isEmpty ? nil : errors.joined(separator: "\n")
    }
    func refreshDay(now: Date = .now) {
        today = CareDay.string(now)
        guard let store else { return }
        do { apply(try store.snapshot()) } catch { loadError = error.localizedDescription }
    }
    private func commit<T>(_ action: (CareStore) throws -> T) throws -> T {
        guard let store else { throw CareError.invalid(loadError ?? "Pflegespeicher nicht verfügbar.") }
        let result = try action(store)
        onCommit?()
        do { apply(try store.snapshot()) } catch { loadError = error.localizedDescription }
        return result
    }
    func saveTask(_ task: CareTask, expected: CareTask? = nil) throws { try commit { try $0.saveTask(task, expected: expected) } }
    func setPaused(_ id: UUID, paused: Bool) throws { try commit { try $0.setPaused(id, paused: paused) } }
    func deleteTask(_ id: UUID) throws { try commit { try $0.deleteTask(id) } }
    @discardableResult
    func complete(_ taskID: UUID, at date: Date = .now, note: String? = nil) throws -> UUID {
        try commit { try $0.complete(taskID, at: date, note: note) }
    }
    func editCompletion(_ id: UUID, at date: Date, note: String?) throws {
        try commit { try $0.editCompletion(id, at: date, note: note) }
    }
    func undoCompletion(_ id: UUID) throws { try commit { try $0.undoCompletion(id) } }
    @discardableResult
    func recordWeight(at date: Date = .now, kg: Decimal, note: String? = nil) throws -> UUID {
        try commit { try $0.recordWeight(at: date, kg: kg, note: note) }
    }
    func editWeight(_ id: UUID, at date: Date, kg: Decimal, note: String?) throws {
        try commit { try $0.editWeight(id, at: date, kg: kg, note: note) }
    }
    func deleteWeight(_ id: UUID) throws { try commit { try $0.deleteWeight(id) } }
    @discardableResult
    func setTarget(kg: Decimal, validFrom: String, note: String? = nil, expected: [WeightTarget]? = nil) throws -> UUID {
        try commit { try $0.setTarget(kg: kg, validFrom: validFrom, note: note, expected: expected) }
    }
    func deleteTarget(_ id: UUID) throws { try commit { try $0.deleteTarget(id) } }
}
