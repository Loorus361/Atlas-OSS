import Foundation

// Navigation destinations; unfinished features have no demo models.
enum RosiePage: String, CaseIterable, Hashable {
    case feeding = "Futter", medications = "Medikamente", walks = "Gassi", care = "Pflege", weight = "Gewicht"
    case appointments = "Tierarzt", insurance = "Versicherung", history = "Verlauf"
    var symbol: String {
        switch self {
        case .feeding: "fork.knife"
        case .medications: "pills"
        case .walks: "figure.walk"
        case .care: "sparkles"
        case .weight: "scalemass"
        case .appointments: "cross.case"
        case .insurance: "doc.text"
        case .history: "clock"
        }
    }
}
