import Foundation

/// Stilles iCloud-Signal „auf einem anderen Gerät hat sich etwas geändert“ (Issue #102). Die App-Delegates leiten es
/// weiter; der Abgleich meldet sich hier an und holt die Änderungen ab, auch wenn die App im Hintergrund geweckt wurde.
@MainActor enum CloudSignal {
    static var onChange: (() async -> Void)?
    static func received() async { await onChange?() }
}
