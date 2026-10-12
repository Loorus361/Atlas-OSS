import MapKit
import SwiftUI

// Gemeinsame Kartenbausteine einer Runde (aus `WalkDetailView` gezogen, damit Entwurf D sie mitnutzt, #79).
// Standardwerte entsprechen exakt der bisherigen Darstellung im Rundenblatt.

/// Karte mit der abgeleiteten Route. Laufende Runde: zusätzlich eigener Standort, Hund am letzten Punkt.
/// Erkannte Aufenthalte (Issue #49) als dezenter Kreis mit Dauer; Antippen zeigt die Uhrzeit von–bis.
struct WalkMap: View {
    let segments: [[CLLocationCoordinate2D]]
    let dwells: [GassiDwell]
    let running: Bool
    /// Farbe der Linie und des Endpunkts.
    var routeColor: Color = .green
    /// Kartenknöpfe (Standort) zeigen; aus z. B. für eine nicht bedienbare Vorschaukachel.
    var showsControls = true
    @State private var position: MapCameraPosition = .automatic
    @State private var selectedDwell: Date?

    var body: some View {
        Map(position: $position) {
            ForEach(dwells) { dwell in
                MapCircle(center: dwell.coordinate, radius: GassiDwellDetection.radiusMeters)
                    .foregroundStyle(.orange.opacity(0.15))
                    .stroke(.orange.opacity(0.7), lineWidth: 1)
            }
            ForEach(segments.indices, id: \.self) { i in
                MapPolyline(coordinates: segments[i])
                    .stroke(routeColor, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            ForEach(dwells) { dwell in
                Annotation("", coordinate: dwell.coordinate, anchor: .center) {
                    DwellLabel(dwell: dwell, expanded: selectedDwell == dwell.id) {
                        selectedDwell = selectedDwell == dwell.id ? nil : dwell.id
                    }
                }
                .annotationTitles(.hidden)
            }
            if let last = segments.last?.last {
                Annotation("", coordinate: last) {
                    Image(systemName: running ? "dog.fill" : "flag.checkered")
                        .font(.caption).padding(6).background(routeColor, in: .circle).foregroundStyle(.white)
                }
            }
            if running { UserAnnotation() }
        }
        .mapControls { if running && showsControls { MapUserLocationButton() } }
        .onAppear { if segments.isEmpty && running { position = .userLocation(fallback: .automatic) } }
    }
}

/// Beschriftung eines Aufenthalts: „Verweilt: 8 min“, aufgeklappt zusätzlich „10:12–10:20“.
struct DwellLabel: View {
    let dwell: GassiDwell
    let expanded: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            VStack(spacing: 1) {
                Text(GassiText.dwell(dwell.duration, rested: dwell.rested))
                if expanded {
                    Text("\(DayKey.time(dwell.startedAt))–\(DayKey.time(dwell.endedAt))")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(.regularMaterial, in: .rect(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(GassiText.dwell(dwell.duration, rested: dwell.rested)), \(DayKey.time(dwell.startedAt)) bis \(DayKey.time(dwell.endedAt))")
    }
}

extension GassiDwell {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
