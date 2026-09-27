import Foundation

/// Startphase einer GPS-Aufzeichnung (Issue #44): Die Route beginnt erst mit einem ausreichend genauen Punkt.
///
/// Positionen vor dem ersten Punkt mit höchstens `requiredAccuracyMeters` werden gepuffert. Kommt bis zur Frist kein
/// solcher Punkt, beginnt die Route mit dem genauesten gepufferten Punkt (bei Gleichstand dem früheren) und übernimmt
/// alle danach gepufferten Punkte; frühere, ungenauere Punkte entfallen. Ohne gepufferten Punkt geht nach der Frist der
/// nächste Punkt unverändert weiter. Danach reicht der Baustein alles unverändert durch; die üblichen Speicherfilter
/// (`GassiRoute.append`) gelten weiterhin. Keine Uhr, kein Core Location: Zeit und Frist gibt die Laufzeit vor.
public struct GassiStartFix: Sendable {
    public static let requiredAccuracyMeters = 20.0
    public static let timeout: TimeInterval = 15

    public let deadline: Date
    public private(set) var isSettled = false
    private var buffer: [GassiRoutePoint] = []

    public init(startedAt: Date, timeout: TimeInterval = GassiStartFix.timeout) {
        deadline = startedAt.addingTimeInterval(timeout)
    }

    /// Nimmt eine neue Position an und liefert die Punkte, die jetzt an die normale Aufzeichnung gehen.
    public mutating func receive(_ point: GassiRoutePoint, now: Date) -> [GassiRoutePoint] {
        if isSettled { return [point] }
        // Frist zuerst: Nach Ablauf gilt der genaueste bisher gepufferte Punkt, auch wenn jetzt ein genauer kommt.
        if now >= deadline { return settle() + [point] }
        if Self.isAccurate(point) {
            isSettled = true
            buffer.removeAll()
            return [point]
        }
        buffer.append(point)
        return []
    }

    /// Frist abgelaufen oder Aufzeichnungsphase endet (Pause, Rundenende): Startpunkt aus dem Puffer wählen.
    /// Wiederholte Aufrufe liefern nichts mehr.
    public mutating func settle() -> [GassiRoutePoint] {
        guard !isSettled else { return [] }
        isSettled = true
        defer { buffer.removeAll() }
        let usable = buffer.indices.filter { Self.hasAccuracy(buffer[$0]) }
        guard let best = usable.min(by: { buffer[$0].horizontalAccuracy < buffer[$1].horizontalAccuracy }) else {
            // Nur Punkte ohne gültige Genauigkeit: unverändert weiterreichen, die Speicherfilter verwerfen sie.
            return buffer
        }
        return Array(buffer[best...])
    }

    static func hasAccuracy(_ point: GassiRoutePoint) -> Bool {
        point.horizontalAccuracy.isFinite && point.horizontalAccuracy >= 0
    }

    static func isAccurate(_ point: GassiRoutePoint) -> Bool {
        hasAccuracy(point) && point.horizontalAccuracy <= requiredAccuracyMeters
    }
}
