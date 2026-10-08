import SwiftUI

/// Bindungen an Felder einer Runde, die jede Änderung sofort über `GassiModel` speichern (aus `ObservationSections`
/// gezogen, damit Entwurf D dieselbe Logik nutzt, #79). Gleicher Wert schreibt nichts.
extension GassiModel {
    func binding<T: Equatable>(_ walk: GassiWalk, _ path: WritableKeyPath<GassiWalk, T>) -> Binding<T> {
        Binding(get: { walk[keyPath: path] }, set: { value in
            guard value != walk[keyPath: path] else { return }
            self.update(walk.id) { $0[keyPath: path] = value }
        })
    }

    /// Merkmal in `extra`: `nil` lässt es wieder offen (unbekannt).
    func flagBinding(_ walk: GassiWalk, _ flag: GassiWalkFlag) -> Binding<Bool?> {
        Binding(get: { walk.flag(flag) }, set: { value in
            guard value != walk.flag(flag) else { return }
            self.update(walk.id) { try $0.setFlag(flag, to: value) }
        })
    }
}
