import SwiftUI

enum Palette {
    static let ink = Color(red: 0.13, green: 0.17, blue: 0.21)
    static let muted = Color(red: 0.39, green: 0.43, blue: 0.48)
    static let blue = Color(red: 0.22, green: 0.39, blue: 0.66)
    static let green = Color(red: 0.24, green: 0.43, blue: 0.35)
    static let orange = Color(red: 0.67, green: 0.37, blue: 0.18)
    static let purple = Color(red: 0.43, green: 0.37, blue: 0.64)
    static let canvas = Color(red: 0.96, green: 0.97, blue: 0.98)
    static let paper = Color(red: 0.98, green: 0.97, blue: 0.94)
    static let line = Color.black.opacity(0.08)
}

enum LayoutDirection: Int, CaseIterable, Identifiable {
    case compass = 1, journal, studio, focus, mosaic
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .compass: "Kompass"
        case .journal: "Tagesbuch"
        case .studio: "Studio"
        case .focus: "Fokus"
        case .mosaic: "Mosaik"
        }
    }
    var subtitle: String {
        switch self {
        case .compass: "Vertraut & geordnet"
        case .journal: "Alles im Zusammenhang"
        case .studio: "Muster & Details"
        case .focus: "Ein Schritt nach dem anderen"
        case .mosaic: "Visuell & großzügig"
        }
    }
    var symbol: String {
        switch self {
        case .compass: "sidebar.left"
        case .journal: "text.book.closed"
        case .studio: "chart.xyaxis.line"
        case .focus: "circle.inset.filled"
        case .mosaic: "square.grid.2x2"
        }
    }
    var accent: Color {
        switch self {
        case .compass: Palette.blue
        case .journal: Palette.orange
        case .studio: Palette.green
        case .focus: Palette.green
        case .mosaic: Palette.purple
        }
    }
    var assessment: String {
        switch self {
        case .compass: "Kurze Wege, vertraute Navigation. Mehr Informationen gleichzeitig im Blick."
        case .journal: "Zusammenhänge werden sichtbar. Für gezielte Auswertungen braucht es einen weiteren Schritt."
        case .studio: "Gut zum Vergleichen und Nachsehen. Im Alltag die informationsreichste Variante."
        case .focus: "Wenig Ablenkung, schnelle Einträge. Details treten bewusst in den Hintergrund."
        case .mosaic: "Große Themenflächen mit klaren Schwerpunkten. Benötigt mehr Platz als eine Liste."
        }
    }
}
