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
    func saveCorrection(_ id: UUID, editor: GassiRouteEditor, baseWalk: GassiWalk? = nil) -> Bool {
        commit {
            try requireStore().saveCorrectedRoute(walkID: id, base: editor.base, corrected: editor.correctedRoute,
                                                  baseMaxAccuracy: editor.initialMaxAccuracyMeters,
                                                  maxAccuracy: editor.state.maxAccuracyMeters, baseWalk: baseWalk)
        }
    }

    // MARK: Nachtragen und Nachzeichnen (Issue #62)

    /// Legt eine nachgetragene Runde an und gibt ihre Kennung zurück. Beobachtungen bleiben leer (nicht „OK“ oder
    /// „Nein“): Sie werden anschließend im Bewertungsblatt erfasst, wie nach einer aufgezeichneten Runde.
    func addManualWalk(start: Date, end: Date, route: [GassiCoordinate]) -> UUID? {
        var created: GassiWalk?
        let saved = commit {
            var draft = GassiWalk(startedAt: start, endedAt: end)
            draft.elevator = nil; draft.hallway = nil; draft.courtyard = nil
            created = try requireStore().addManualWalk(draft, route: route)
        }
        return saved ? created?.id : nil
    }

    func canDrawRoute(_ walk: GassiWalk) -> Bool {
        _ = routeEditingRevision
        _ = displaySegments(walk.id) // Neu lesen, sobald sich die Route ändert.
        return (try? requireStore().canDrawRoute(walk)) ?? false
    }

    /// Route einer vorhandenen Runde nachzeichnen bzw. eine gezeichnete Route neu sichern. `baseWalk`/`baseRoute`:
    /// Stand beim Öffnen; inzwischen geänderte Runden werden nicht überschrieben.
    func saveDrawnRoute(_ id: UUID, baseWalk: GassiWalk, baseRoute: GassiRoute?, points: [GassiCoordinate]) -> Bool {
        commit {
            try requireStore().saveDrawnRoute(walkID: id, baseWalk: baseWalk, baseRoute: baseRoute, points: points)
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
