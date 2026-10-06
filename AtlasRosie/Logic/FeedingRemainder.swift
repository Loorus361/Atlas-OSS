import Foundation

/// Wann nach allen geplanten Mahlzeiten noch ein relevanter Kalorienrest offen ist (Issue #50).
/// Zentrale Schwelle für „Heute“ (iPhone) und die Futtererinnerung (#58); gerechnet mit ungerundeten Kalorien.
enum FeedingRemainder {
    /// Ein Rest zählt erst oberhalb dieses Anteils am Tagesziel.
    static let threshold = 0.10

    /// Offener Rest in kcal, wenn er die Schwelle überschreitet; sonst `nil`. Ohne brauchbares Tagesziel
    /// gibt es keinen Rest (nicht erfinden).
    static func relevant(targetKcal: Double, consumedKcal: Double) -> Double? {
        guard targetKcal.isFinite, targetKcal > 0, consumedKcal.isFinite else { return nil }
        let rest = targetKcal - consumedKcal
        return rest > targetKcal * threshold ? rest : nil
    }
}
