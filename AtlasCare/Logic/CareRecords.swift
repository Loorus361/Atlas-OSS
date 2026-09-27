import Foundation

enum CareIntervalUnit: String, Codable, CaseIterable, Sendable { case day, week, month }

struct CareTask: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var title: String
    var schedule: CareSchedule
    var startDay: String
    var pausedAt: Date?
    var recordsWeight = false
    var note: String?
}

struct CareCompletion: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var taskID: UUID
    var day: String
    var doneAt: Date
    var note: String?
    var weightID: UUID?
}

struct WeightEntry: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var day: String
    var measuredAt: Date
    var kg: Decimal
    var note: String?
}

struct WeightTarget: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var kg: Decimal
    var validFrom: String
    var note: String?
}

enum CareError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let message) = self { message } else { nil } }
}

enum CareValidation {
    static func task(_ task: CareTask) throws {
        guard !task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              task.title.utf8.count <= 1000 else {
            throw CareError.invalid("Titel prüfen.")
        }
        try task.schedule.validate()
        try note(task.note)
        _ = try CareDay.date(task.startDay)
        if let date = task.pausedAt { try timestamp(date) }
    }
    static func weight(_ kg: Decimal) throws {
        var value = kg, rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        guard !kg.isNaN, kg > 0, kg <= 100, rounded == kg else {
            throw CareError.invalid("Gewicht muss größer als 0 und höchstens 100 kg sein, mit maximal zwei Nachkommastellen.")
        }
    }
    static func note(_ text: String?) throws {
        guard (text?.utf8.count ?? 0) <= 100_000 else { throw CareError.invalid("Notiz ist zu lang.") }
    }
    static func timestamp(_ date: Date) throws {
        guard date.timeIntervalSince1970.isFinite else { throw CareError.invalid("Ungültiger Zeitpunkt.") }
    }
}
