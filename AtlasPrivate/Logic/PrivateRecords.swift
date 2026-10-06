import Foundation

struct PrivateTracker: Identifiable, Codable, Equatable, Sendable {
    static let psylliumID = UUID(uuidString: "5c8f3e2a-1b7d-4f60-9a4e-0d1f2c3b4a01")!
    var id = UUID()
    var title: String
    var unit: String?
    var defaultAmount: Decimal?
    var archivedAt: Date?
}
struct PrivateIntake: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var trackerID: UUID
    var day: String
    var takenAt: Date
    var amount: Decimal?
    var unit: String?
    var note: String?
}
struct PrivateWeight: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var day: String
    var measuredAt: Date
    var kg: Decimal
    var note: String?
}
struct PrivateWeightTarget: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var kg: Decimal
    var validFrom: String
    var note: String?
}
enum PrivateError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let message) = self { message } else { nil } }
}

enum PrivateValidation {
    static func tracker(_ tracker: PrivateTracker) throws {
        guard !tracker.title.isEmpty, tracker.title == tracker.title.trimmingCharacters(in: .whitespacesAndNewlines),
              tracker.title.utf8.count <= 200 else { throw PrivateError.invalid("Name prüfen (höchstens 200 Bytes).") }
        try unit(tracker.unit); try amount(tracker.defaultAmount)
        if let date = tracker.archivedAt { try timestamp(date) }
    }
    static func weight(_ kg: Decimal) throws {
        var value = kg, rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        guard !kg.isNaN, kg > 0, kg <= 300, rounded == kg else {
            throw PrivateError.invalid("Gewicht muss größer als 0 und höchstens 300 kg sein, mit maximal zwei Nachkommastellen.")
        }
    }
    static func amount(_ value: Decimal?) throws {
        guard var value else { return }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 3, .plain)
        guard !value.isNaN, value > 0, value <= 100000, rounded == value else {
            throw PrivateError.invalid("Menge muss größer als 0 und höchstens 100000 sein, mit maximal drei Nachkommastellen.")
        }
    }
    static func unit(_ text: String?) throws {
        guard let text else { return }
        guard !text.isEmpty, text == text.trimmingCharacters(in: .whitespacesAndNewlines), text.utf8.count <= 50
        else { throw PrivateError.invalid("Einheit prüfen (höchstens 50 Bytes).") }
    }
    static func note(_ text: String?) throws {
        guard (text?.utf8.count ?? 0) <= 100000 else { throw PrivateError.invalid("Notiz ist zu lang.") }
    }
    static func timestamp(_ date: Date) throws {
        guard date.timeIntervalSince1970.isFinite else { throw PrivateError.invalid("Ungültiger Zeitpunkt.") }
    }
    static func day(_ day: String, at date: Date) throws {
        try timestamp(date); _ = try PrivateDay.date(day)
        guard PrivateDay.string(date) == day else { throw PrivateError.invalid("Tag und Zeitpunkt stimmen nicht überein.") }
    }
}

func privateOptionalText(_ text: String?) -> String? {
    guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
    return text
}
