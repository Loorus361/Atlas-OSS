import Observation
import SwiftUI

/// Runde, die als Blatt geöffnet werden soll (z. B. aus der Live Activity); DRootView öffnet sie und setzt zurück.
@MainActor @Observable
final class GassiPresentation {
    var walkID: UUID?
}
