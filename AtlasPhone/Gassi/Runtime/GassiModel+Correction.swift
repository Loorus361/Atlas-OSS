import Foundation

/// Routenkorrektur (Issue #70): Lesen, Sichern, Original wiederherstellen. Regeln liegen im Speicher
/// (`GassiCorrectionStore`), hochgeladen wird über den gewohnten Abgleich.
extension GassiModel {
    /// Gespeicherte Route als Grundlage der Korrektur.
    func routeForCorrection(_ id: UUID) -> GassiRoute? {
        do { return try requireStore().route(id) } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    func saveCorrection(_ id: UUID, editor: GassiRouteEditor) -> Bool {
        commit {
            try requireStore().saveCorrectedRoute(walkID: id, base: editor.base, corrected: editor.correctedRoute,
                                                  baseMaxAccuracy: editor.initialMaxAccuracyMeters,
                                                  maxAccuracy: editor.state.maxAccuracyMeters)
        }
    }

    /// Ablauf des aufbewahrten Originals; nil, wenn keins (mehr) da ist.
    func correctionOriginalExpiry(_ id: UUID) -> Date? {
        _ = displaySegments(id) // Neu lesen, sobald sich die Route ändert.
        return try? requireStore().correctionOriginalExpiry(walkID: id)
    }

    @discardableResult
    func restoreCorrectionOriginal(_ id: UUID) -> Bool {
        commit { try requireStore().restoreCorrectionOriginal(walkID: id) }
    }
}
