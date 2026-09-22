import SwiftUI
import Observation

// Deliberately isolated, synthetic presentation data. This is not the future domain model.
struct DemoEvent: Identifiable {
    let id: UUID
    let time: String
    let title: String
    let subtitle: String
    let kind: DemoKind

    init(time: String, title: String, subtitle: String, kind: DemoKind) {
        id = UUID()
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
    private(set) var events = [
        DemoEvent(time: "12:45", title: "Eine Runde durch den Park", subtitle: "22 Min. · 1,1 km · Motivation: gut", kind: .walk),
        DemoEvent(time: "12:00", title: "Mittagsportion", subtitle: "70 g Trockenfutter · 210 kcal", kind: .food),
        DemoEvent(time: "08:30", title: "Die erste Runde", subtitle: "32 Min. · 1,7 km · Motivation: gut", kind: .walk),
        DemoEvent(time: "08:00", title: "Frühstück", subtitle: "80 g Trockenfutter · 280 kcal", kind: .food)
    ]
    private(set) var foodEnergy = 490
    private(set) var walkMinutes = 54
    private(set) var walkCount = 2
    let targetEnergy = 760

    func add(kind: DemoKind, title: String, note: String, amount: Int) {
        let suffix: String
        switch kind {
        case .food:
            foodEnergy += amount
            suffix = "\(amount) kcal"
        case .walk:
            walkMinutes += amount
            walkCount += 1
            suffix = "\(amount) Min."
        case .vet, .insurance:
            suffix = "Entwurf"
        }
        events.insert(DemoEvent(time: "Neu", title: title, subtitle: note.isEmpty ? suffix : "\(suffix) · \(note)", kind: kind), at: 0)
        notice = "Beispieleintrag hinzugefügt · bleibt nur bis zum Beenden der App"
        sheet = nil
    }
}
