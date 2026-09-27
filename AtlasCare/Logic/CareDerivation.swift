import Foundation

enum CareTaskStatus: Equatable, Sendable {
    case overdue(days: Int), today, soon(days: Int), later(days: Int), paused
    var rank: Int {
        switch self { case .overdue: 0; case .today: 1; case .soon: 2; case .later: 3; case .paused: 4 }
    }
}

struct CareTaskState: Identifiable, Equatable, Sendable {
    var task: CareTask
    var dueDay: String?
    var status: CareTaskStatus
    var id: UUID { task.id }
}

enum CareDerivation {
    static func soonWindow(_ task: CareTask) -> Int {
        guard case .interval(let count, let unit) = task.schedule else { return 0 }
        return min(7, count * (unit == .month ? 30 : unit == .week ? 7 : 1) / 4)
    }
    /// Übergabe enthält ausschließlich nicht zurückgenommene Erledigungen.
    static func state(_ task: CareTask, completions: [CareCompletion], today: String) throws -> CareTaskState {
        try CareValidation.task(task)
        if task.pausedAt != nil { return CareTaskState(task: task, dueDay: nil, status: .paused) }
        let last = completions.filter { $0.taskID == task.id }.map(\.day).max()
        let due: String
        switch task.schedule {
        case .interval(let count, let unit):
            due = max(task.startDay, try last.map { try CareDay.adding(count, unit: unit, to: $0) } ?? task.startDay)
        case .weekdays(let weekdays):
            let earliest = max(task.startDay, try last.map { try CareDay.adding(1, unit: .day, to: $0) } ?? task.startDay)
            due = try CareDay.next(weekdays: weekdays, onOrAfter: earliest)
        }
        let days = try CareDay.distance(from: today, to: due)
        let status: CareTaskStatus = days < 0 ? .overdue(days: -days) : days == 0 ? .today :
            days <= soonWindow(task) ? .soon(days: days) : .later(days: days)
        return CareTaskState(task: task, dueDay: due, status: status)
    }
    static func target(on day: String, targets: [WeightTarget]) -> WeightTarget? {
        targets.filter { $0.validFrom <= day }.max {
            ($0.validFrom, $0.id.uuidString) < ($1.validFrom, $1.id.uuidString)
        }
    }
    static func distanceToTarget(_ entry: WeightEntry, targets: [WeightTarget]) -> Decimal? {
        target(on: entry.day, targets: targets).map { entry.kg - $0.kg }
    }
    static func change(_ entry: WeightEntry, weights: [WeightEntry]) -> Decimal? {
        let ordered = weights.sorted { ($0.measuredAt, $0.id.uuidString) < ($1.measuredAt, $1.id.uuidString) }
        guard let index = ordered.firstIndex(where: { $0.id == entry.id }), index > 0 else { return nil }
        return entry.kg - ordered[index - 1].kg
    }
}
