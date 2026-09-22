import SwiftUI
import Observation

// Deliberately isolated, synthetic presentation data. This is not the future domain model.
struct DemoEvent: Identifiable {
    let id: UUID
    let time: String
    let title: String
    let subtitle: String
    let kind: DemoKind

    init(id: UUID = UUID(), time: String, title: String, subtitle: String, kind: DemoKind) {
        self.id = id
        self.time = time
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
    }
}

enum DemoKind: String, CaseIterable, Identifiable {
    case food = "Futter", walk = "Gassi", vet = "Tierarzt", insurance = "Versicherung"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .food: "fork.knife"
        case .walk: "figure.walk"
        case .vet: "cross.case"
        case .insurance: "doc.text"
        }
    }
    var color: Color {
        switch self {
        case .food: Palette.orange
        case .walk: Palette.green
        case .vet: Palette.blue
        case .insurance: Palette.purple
        }
    }
}

enum DemoSheet: String, Identifiable {
    case food, walk, vet, insurance, history, newFood, newWalk, newVet, newInsurance
    var id: String { rawValue }
    var kind: DemoKind {
        switch self {
        case .food, .newFood: .food
        case .walk, .newWalk, .history: .walk
        case .vet, .newVet: .vet
        case .insurance, .newInsurance: .insurance
        }
    }
    var isNew: Bool { rawValue.hasPrefix("new") }
    static func detail(_ kind: DemoKind) -> Self {
        switch kind {
        case .food: .food
        case .walk: .walk
        case .vet: .vet
        case .insurance: .insurance
        }
    }
}

@MainActor @Observable
final class DemoSession {
    var sheet: DemoSheet?
    var notice: String?
    let feeding = DemoFixtures.feeding()
    let appointments = AppointmentBook(appointments: [
        VetAppointment(id: UUID(), title: "Physiotherapie", date: DemoFixtures.date(day: 25, hour: 16),
                       notes: "Gangbild nach längeren Runden besprechen. Fragen zu den Übungen für zu Hause.")
    ], referenceDate: DemoFixtures.date(day: 22, hour: 13))
    let insurance = InsuranceCases(records: [
        InsuranceCase(id: UUID(), title: "Kontrolltermin · 18. September", invoiceAmount: 168,
                      submittedAmount: 168, approvedAmount: nil, receivedAmount: 0, isClosed: false)
    ])
    private(set) var otherEvents = [
        DemoEvent(time: "12:45", title: "Gassirunde im Park", subtitle: "22 Min. · 1,1 km · Motivation: gut", kind: .walk),
        DemoEvent(time: "08:30", title: "Morgenrunde", subtitle: "32 Min. · 1,7 km · Motivation: gut", kind: .walk)
    ]
    var events: [DemoEvent] {
        let foodEvents = feeding.completed.map { meal in
            let portions = meal.portions.filter { $0.grams > 0 }.map { "\(Self.number($0.grams)) g \($0.food.name)" }.joined(separator: " · ")
            return DemoEvent(id: meal.id, time: meal.time, title: meal.name,
                             subtitle: "\(portions) · \(Self.number(meal.kcal)) kcal", kind: .food)
        }
        return (otherEvents + foodEvents).sorted { $0.time > $1.time }
    }
    var foodEnergy: Int { Int(feeding.consumed.rounded()) }
    var targetEnergy: Int { Int(feeding.targetKcal) }
    private(set) var walkMinutes = 54
    private(set) var walkCount = 2

    static func number(_ value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(0...1)))
    }

    func feed(mealID: UUID) {
        guard feeding.feed(mealID: mealID, time: "13:00") != nil else { return }
        notice = "Fütterung gespeichert · Beispieldaten"
        sheet = nil
    }

    func add(kind: DemoKind, title: String, note: String, amount: Int) {
        let suffix: String
        switch kind {
        case .food: return // All food entry surfaces use FeedingDay and gram snapshots.
        case .walk:
            walkMinutes += amount
            walkCount += 1
            suffix = "\(amount) Min."
        case .vet, .insurance:
            insurance.addDraft(title: title)
            suffix = "Entwurf"
        }
        otherEvents.insert(DemoEvent(time: "Neu", title: title, subtitle: note.isEmpty ? suffix : "\(suffix) · \(note)", kind: kind), at: 0)
        notice = "Beispieleintrag hinzugefügt · bleibt nur bis zum Beenden der App"
        sheet = nil
    }
}
