import SwiftUI

// App navigation owns no example records or storage.
enum WorkspaceArea: String, CaseIterable, Identifiable {
    case rosie = "Rosie", work = "Arbeit", personal = "Privat", health = "Gesundheit"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .rosie: "dog.fill"
        case .work: "briefcase"
        case .personal: "person"
        case .health: "cross.case"
        }
    }
    var pages: [WorkspacePage] {
        switch self {
        case .rosie: [.overview] + RosiePage.allCases.map(WorkspacePage.rosie)
        // Privat hat noch keine Übersicht; die Fachseiten genügen (Issue #47).
        case .personal: PersonalPage.allCases.map(WorkspacePage.personal)
        // Gesundheit am Mac nur lesend; erfasst wird am iPhone (Issue #82).
        case .health: HealthPage.allCases.map(WorkspacePage.health)
        case .work: [.overview]
        }
    }
}

/// Seiten des Bereichs Privat (docs/PRIVAT.md). Weitere Privat-Module (#59, #52) ergänzen hier ihre Seite.
enum PersonalPage: String, CaseIterable, Hashable {
    case intakes = "Einnahmen", weight = "Gewicht"
    var symbol: String {
        switch self {
        case .intakes: "pills.circle"
        case .weight: "scalemass"
        }
    }
}

/// Seiten des Bereichs Gesundheit (docs/GESUNDHEIT.md).
enum HealthPage: String, CaseIterable, Hashable {
    case overview = "Erstattungen", invoices = "Rechnungen"
    var symbol: String {
        switch self {
        case .overview: "chart.bar.xaxis"
        case .invoices: "doc.text"
        }
    }
}

enum WorkspacePage: Hashable {
    case overview, notes, trash, rosie(RosiePage), personal(PersonalPage), health(HealthPage)
    /// Seiten, die in jedem Bereich gleich sind (bereichsübergreifend).
    static let global: [WorkspacePage] = [.notes, .trash]
    var title: String {
        switch self {
        case .overview: "Übersicht"
        case .notes: "Notizen"
        case .trash: "Zuletzt gelöscht"
        case .rosie(let page): page.rawValue
        case .personal(let page): page.rawValue
        case .health(let page): page.rawValue
        }
    }
    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .notes: "note.text"
        case .trash: "trash"
        case .rosie(let page): page.symbol
        case .personal(let page): page.symbol
        case .health(let page): page.symbol
        }
    }
}

/// Scene actions exposed to the menu bar.
struct WorkspaceCommands {
    let pages: [WorkspacePage]
    let select: (WorkspacePage) -> Void
}

extension FocusedValues {
    @Entry var workspaceCommands: WorkspaceCommands?
}

struct AtlasCommands: Commands {
    @FocusedValue(\.workspaceCommands) private var workspace
    var body: some Commands {
        SidebarCommands()
        CommandMenu("Gehe zu") {
            // ⌘1 … ⌘9 in sidebar order.
            ForEach(Array((workspace?.pages ?? []).prefix(9).enumerated()), id: \.offset) { index, page in
                Button(page.title) { workspace?.select(page) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            }
        }
    }
}
