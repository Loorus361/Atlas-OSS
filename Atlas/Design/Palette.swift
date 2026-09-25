import SwiftUI
import AppKit

/// Semantic colors with light and dark variants. Text follows the system label colors;
/// the accent comes from the asset catalog so native controls use the same blue.
enum Palette {
    static let ink = Color.primary
    static let muted = Color.secondary
    static let blue = Color.accentColor
    static let green = dynamic(light: (0.24, 0.43, 0.35), dark: (0.45, 0.74, 0.60))
    static let orange = dynamic(light: (0.67, 0.37, 0.18), dark: (0.93, 0.62, 0.40))
    static let purple = dynamic(light: (0.43, 0.37, 0.64), dark: (0.70, 0.64, 0.94))
    /// Content background behind cards.
    static let canvas = dynamic(light: (0.96, 0.97, 0.98), dark: (0.11, 0.11, 0.12))
    /// Cards, inputs and other raised surfaces.
    static let surface = dynamic(light: (1, 1, 1), dark: (0.17, 0.17, 0.18))
    /// Quiet fill inside a surface, e.g. an amount row.
    static let fill = dynamic(light: (0.96, 0.97, 0.98), dark: (0.22, 0.22, 0.235))
    static let line = Color.primary.opacity(0.09)

    private static func dynamic(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: value.0, green: value.1, blue: value.2, alpha: 1)
        })
    }
}
