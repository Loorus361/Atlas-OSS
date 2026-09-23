import Foundation

// App navigation owns no example records or storage.
enum WorkspaceArea: String, CaseIterable, Identifiable {
    case rosie = "Rosie", work = "Arbeit", personal = "Privat"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .rosie: "dog.fill"
        case .work: "briefcase"
        case .personal: "person"
        }
    }
    var pages: [WorkspacePage] {
        switch self {
        case .rosie: [.overview] + RosiePage.allCases.map(WorkspacePage.rosie)
        case .work, .personal: [.overview]
        }
    }
}

enum WorkspacePage: Hashable {
    case overview, rosie(RosiePage), settings
    var title: String {
        switch self {
        case .overview: "Übersicht"
        case .rosie(let page): page.rawValue
        case .settings: "Einstellungen"
        }
    }
    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .rosie(let page): page.symbol
        case .settings: "gearshape"
        }
    }
}
