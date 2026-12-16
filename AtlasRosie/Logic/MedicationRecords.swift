import Foundation

enum MedicationSlot: String, CaseIterable, Codable, Identifiable {
    case morning = "Morgens", noon = "Mittags", afternoon = "Nachmittags", evening = "Abends", night = "Zur Nacht"
    // Keep the legacy raw value so old records retain their meaning.
    static let selectable: [Self] = [.morning, .noon, .afternoon, .evening]
    var id: Self { self }
}

/// Ab wann eine Tageszeit in „Heute“ (iPhone) und der Übersicht (Mac) als anstehend gilt.
/// Festgelegt von Carlos am 27.09.2026 (Issue #10); gilt für alle Medikamente gleich.
extension MedicationSlot {
    /// Minuten nach Mitternacht (Ortszeit Berlin). „Zur Nacht“ ist nur noch in alten Einträgen möglich
    /// und gilt wie „Abends“.
    var dueMinute: Int {
        switch self {
        case .morning: 0
        case .noon: 10 * 60 + 30
        case .afternoon: 13 * 60 + 30
        case .evening, .night: 17 * 60 + 30
        }
    }

    /// „10:30“
    var dueTime: String { String(format: "%02d:%02d", dueMinute / 60, dueMinute % 60) }

    /// `true`, sobald die Uhrzeit von `date` die Grenze dieser Tageszeit erreicht hat. Betrachtet nur die
    /// Uhrzeit: Ob `date` zum angezeigten Tag gehört, prüft der Aufrufer.
    func isDue(at date: Date) -> Bool {
        let parts = DayKey.calendar.dateComponents([.hour, .minute], from: date)
        return parts.hour! * 60 + parts.minute! >= dueMinute
    }

    /// Tageszeit, in die eine Uhrzeit fällt (Grenzen wie `dueMinute`). Einnahmezeiten mit Uhrzeit (Issue #84) tragen
    /// sie weiter mit, weil Server und Gaben eine Tageszeit verlangen; maßgeblich für „fällig“ ist die Uhrzeit.
    /// Vorschlag, wenn eine Einnahmezeit nur mit Tageszeit eine Uhrzeit bekommt (Formularvorgabe, keine Fälligkeit).
    var suggestedMinute: Int {
        switch self {
        case .morning: 8 * 60
        case .noon: 12 * 60
        case .afternoon: 15 * 60
        case .evening, .night: 19 * 60
        }
    }

    static func containing(minute: Int) -> MedicationSlot {
        selectable.last { $0.dueMinute <= minute } ?? .morning
    }
}

struct MedicationSchedule: Codable, Identifiable, Equatable {
    var id = UUID()
    var medicationID: String
    var name: String
    var amount: String
    var unit: String
    var slot: MedicationSlot
    var startDate: String
    var endDate: String?
    /// Uhrzeit in Minuten nach Mitternacht (Berlin), ab der die Einnahme ansteht (Issue #84). `nil` bei älteren
    /// Einnahmezeiten, die nur eine Tageszeit kennen; für sie gilt weiter deren Grenze.
    var dueMinute: Int?

    /// Einnahmezeit mit Uhrzeit; die Tageszeit wird daraus abgeleitet.
    init(id: UUID = UUID(), medicationID: String, name: String, amount: String, unit: String, dueMinute: Int,
         startDate: String, endDate: String? = nil) {
        self.init(id: id, medicationID: medicationID, name: name, amount: amount, unit: unit,
                  slot: .containing(minute: dueMinute), startDate: startDate, endDate: endDate, dueMinute: dueMinute)
    }

    init(id: UUID = UUID(), medicationID: String, name: String, amount: String, unit: String, slot: MedicationSlot,
         startDate: String, endDate: String? = nil, dueMinute: Int? = nil) {
        self.id = id; self.medicationID = medicationID; self.name = name; self.amount = amount; self.unit = unit
        self.slot = slot; self.startDate = startDate; self.endDate = endDate; self.dueMinute = dueMinute
    }

    func applies(to day: String) -> Bool { startDate <= day && (endDate == nil || day < endDate!) }
    var lastDay: Date? {
        guard let endDate, let end = DayKey.date(endDate) else { return nil }
        return DayKey.calendar.date(byAdding: .day, value: -1, to: end)
    }

    mutating func setLastDay(_ day: Date?) {
        endDate = day.map { DayKey.string(DayKey.calendar.date(byAdding: .day, value: 1, to: $0)!) }
    }

    func validate() throws {
        if let endDate, DayKey.date(endDate) == nil || endDate <= startDate {
            throw FeedingFailure.invalid("Der letzte Einnahmetag darf nicht vor dem Beginn liegen.")
        }
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              DayKey.date(startDate) != nil else { throw FeedingFailure.invalid("Name, Menge, Einheit und Startdatum ausfüllen.") }
        if let dueMinute {
            // Maßgeblich ist die Uhrzeit; eine abweichende Tageszeit (z. B. von einer älteren App geändert) blockiert nichts.
            guard (0..<24 * 60).contains(dueMinute) else { throw FeedingFailure.invalid("Ungültige Uhrzeit einer Einnahmezeit.") }
        }
    }
}

/// Fälligkeit und Anzeige einer Einnahmezeit: Uhrzeit, sonst (ältere Einträge) die Grenze der Tageszeit.
extension MedicationSchedule {
    var effectiveDueMinute: Int { dueMinute ?? slot.dueMinute }
    /// „08:00“
    var dueTime: String { String(format: "%02d:%02d", effectiveDueMinute / 60, effectiveDueMinute % 60) }
    /// Bezeichnung in Listen: die Uhrzeit, bei älteren Einnahmezeiten die Tageszeit.
    var timeLabel: String { dueMinute == nil ? slot.rawValue : "\(dueTime) Uhr" }
    /// Tageszeit nur bei älteren Einnahmezeiten ohne Uhrzeit (sonst steht die Uhrzeit schon bei „ab …“).
    var slotLabel: String? { dueMinute == nil ? slot.rawValue : nil }

    /// `true`, sobald die Uhrzeit von `date` die Fälligkeit erreicht hat. Betrachtet nur die Uhrzeit.
    func isDue(at date: Date) -> Bool {
        let parts = DayKey.calendar.dateComponents([.hour, .minute], from: date)
        return parts.hour! * 60 + parts.minute! >= effectiveDueMinute
    }

    /// Reihenfolge in Listen: nach Fälligkeit, Name und Beginn.
    static func byTime(_ a: Self, _ b: Self) -> Bool {
        (a.effectiveDueMinute, a.name, a.startDate) < (b.effectiveDueMinute, b.name, b.startDate)
    }

    /// Gleiche Einnahme im Sinne der Doppelprüfung: gleiches Medikament zur gleichen Uhrzeit bzw. Tageszeit.
    func sameTime(as other: Self) -> Bool {
        guard medicationID == other.medicationID else { return false }
        if let dueMinute, let otherMinute = other.dueMinute { return dueMinute == otherMinute }
        if dueMinute == nil, other.dueMinute == nil { return slot == other.slot }
        return effectiveDueMinute == other.effectiveDueMinute
    }

    /// Einnahmezeiten mit gleicher Fälligkeit und Bezeichnung zusammengefasst, nach Uhrzeit geordnet (Abschnitte am Mac).
    static func grouped(_ schedules: [Self]) -> [(label: String, schedules: [Self])] {
        var groups: [(label: String, minute: Int, schedules: [Self])] = []
        for schedule in schedules.sorted(by: byTime) {
            if let last = groups.indices.last, groups[last].label == schedule.timeLabel,
               groups[last].minute == schedule.effectiveDueMinute {
                groups[last].schedules.append(schedule)
            } else {
                groups.append((schedule.timeLabel, schedule.effectiveDueMinute, [schedule]))
            }
        }
        return groups.map { ($0.label, $0.schedules) }
    }
}

struct MedicationAdministration: Codable, Identifiable {
    var id = UUID()
    let scheduleID: UUID?
    let day: String
    let name: String
    let amount: String
    let unit: String
    let slot: MedicationSlot?
    let givenAt: Date
    var voidedAt: Date?
    var medicationID: String?
    // Deliberately no mealID: recording or correcting food cannot mark a medication given.
}

/// A recorded event, with no invented recurring schedule or daypart.
struct MedicationDoseDraft {
    var id = UUID()
    var medicationID: String
    var name: String
    var amount: String
    var unit: String
}
