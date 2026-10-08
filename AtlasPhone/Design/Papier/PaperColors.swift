#if ATLAS_BETA
import SwiftUI
import UIKit

// Farben „Papier mit Bereichsfarben“ (Entwurf D, docs/design/GESTALTUNG.md). Hell exakt nach dem Entwurf
// (~/Projekte/Atlas-Design, `renderVals()` Variante Papier). Dunkel ist eine abgeleitete dunkle Papier-Fassung und
// VORLÄUFIG: Der Entwurf zeichnet keinen dunklen Modus. Bis zur Abnahme von D nur in Atlas Beta (#79).

enum Paper {
    static let background = dynamic(0xF3EFE6, dark: 0x1B1916)
    static let card = dynamic(0xFBF9F4, dark: 0x26231F)
    /// Tinte: Text und dunkle Knöpfe („Erfassen“, Hauptknöpfe).
    static let ink = dynamic(0x211E1A, dark: 0xEEE8DD)
    /// Schrift und Symbole auf Tinte.
    static let onInk = dynamic(0xFFFFFF, dark: 0x1B1916)
    static let secondary = dynamic(0x625C52, dark: 0xABA393)
    static let line = dynamic(0xE7E1D5, dark: 0x38332D)
    /// Neutrale Fläche für Kapseln, Chips und den Einklappknopf.
    static let surface = dynamic(0xECE6DA, dark: 0x34302A)
    /// Umriss des leeren Kreises.
    static let outline = dynamic(0x8C8475, dark: 0x968E7F)
    static let arrow = dynamic(0xB3AB9C, dark: 0x6F685D)
    /// Hintergrund leiser Zeilen („Später“, „Erledigt“).
    static let quiet = dynamic(0xF7F3EB, dark: 0x211E1B)
    static let overdue = dynamic(0xA23A1E, dark: 0xE07B5C)
    /// Läuft, erledigt, Gassi.
    static let running = dynamic(0x3E6B3A, dark: 0x7DB074)

    static func dynamic(_ light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

/// Bereiche in Heute. Die Bereichsfarbe erscheint nur am Symbol, am Stand-Band und am Plus (heller Ton).
enum PaperArea: String, CaseIterable, Identifiable {
    case rosie, privat, arbeit
    var id: Self { self }

    var title: String {
        switch self {
        case .rosie: "Rosie"
        case .privat: "Privat"
        case .arbeit: "Arbeit"
        }
    }

    var symbol: String {
        switch self {
        case .rosie: "pawprint.fill"
        case .privat: "person.fill"
        case .arbeit: "briefcase.fill"
        }
    }

    /// Bereichsfarbe (Symbolfläche).
    var color: Color {
        switch self {
        case .rosie: Paper.dynamic(0x9C6B1C, dark: 0xD3A55B)
        case .privat: Paper.dynamic(0x3F6F68, dark: 0x7FB2A9)
        // Arbeit: nur die Farbe stammt aus dem Entwurf; hell/dunkel/Bandlinie selbst abgeleitet.
        case .arbeit: Paper.dynamic(0x6B5A86, dark: 0xA897C6)
        }
    }

    /// Heller Ton: Fläche des Plus und des Stand-Bands.
    var light: Color {
        switch self {
        case .rosie: Paper.dynamic(0xF1E3C6, dark: 0x3B2E1B)
        case .privat: Paper.dynamic(0xDCE8E3, dark: 0x1E3431)
        case .arbeit: Paper.dynamic(0xE6E0EE, dark: 0x2D2740)
        }
    }

    /// Dunkler Ton: Zeichen auf dem hellen Ton (Plus, Beschriftung im Stand-Band).
    var dark: Color {
        switch self {
        case .rosie: Paper.dynamic(0x6B470B, dark: 0xF0D9AA)
        case .privat: Paper.dynamic(0x2B504B, dark: 0xCFE5DE)
        case .arbeit: Paper.dynamic(0x4A3D5E, dark: 0xDED4EE)
        }
    }

    /// Trennlinien im und um das Stand-Band (Rosie aus dem Entwurf, Privat/Arbeit abgeleitet).
    var standLine: Color {
        switch self {
        case .rosie: Paper.dynamic(0xE2CFA6, dark: 0x55432A)
        case .privat: Paper.dynamic(0xC3D6CF, dark: 0x2F4A46)
        case .arbeit: Paper.dynamic(0xD3C9E0, dark: 0x433A58)
        }
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#endif
