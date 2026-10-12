import MapKit
import SwiftUI

/// Karte einer Runde mit der abgeleiteten Route, Start- und Endpunkt. Nur zum Ansehen: Die Karte fängt kein
/// Scrollen ab, damit die Seite darüber scrollbar bleibt. Erkannte Aufenthalte (Issue #49) als dezenter Kreis mit
/// Dauer; die Uhrzeit von–bis steht im Hinweis beim Darüberfahren.
struct GassiRouteMap: View {
    let walk: GassiWalk
    let segments: [[CLLocationCoordinate2D]]
    var dwells: [GassiDwell] = []

    var body: some View {
        if segments.isEmpty {
            RoundedRectangle(cornerRadius: 10).fill(Palette.fill)
                .overlay {
                    Label(placeholder, systemImage: "map").font(.callout).foregroundStyle(Palette.muted)
                        .multilineTextAlignment(.center).padding()
                }
        } else {
            Map(initialPosition: .automatic, interactionModes: []) {
                ForEach(dwells) { dwell in
                    MapCircle(center: dwell.coordinate, radius: GassiDwellDetection.radiusMeters)
                        .foregroundStyle(Palette.orange.opacity(0.15))
                        .stroke(Palette.orange.opacity(0.7), lineWidth: 1)
                }
                ForEach(segments.indices, id: \.self) { i in
                    MapPolyline(coordinates: segments[i])
                        .stroke(Palette.green, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }
                if let first = segments.first?.first {
                    Annotation("Start", coordinate: first) {
                        Circle().fill(.white).stroke(Palette.green, lineWidth: 3).frame(width: 11, height: 11)
                    }
                    .annotationTitles(.hidden)
                }
                ForEach(walk.applyingRest(to: dwells)) { dwell in
                    Annotation(GassiText.dwell(dwell.duration, rested: dwell.rested), coordinate: dwell.coordinate, anchor: .center) {
                        Text(GassiText.dwell(dwell.duration, rested: dwell.rested))
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.regularMaterial, in: .rect(cornerRadius: 6))
                            .help("\(DayKey.time(dwell.startedAt))–\(DayKey.time(dwell.endedAt)) Uhr")
                    }
                    .annotationTitles(.hidden)
                }
                if let last = segments.last?.last {
                    Annotation("Ende", coordinate: last) {
                        Image(systemName: "flag.checkered").font(.caption2).padding(5)
                            .background(Palette.green, in: .circle).foregroundStyle(.white)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .clipShape(.rect(cornerRadius: 10))
        }
    }

    private var placeholder: String {
        if !walk.routeRequested { return "Ohne Route aufgezeichnet" }
        if walk.isRunning { return "Die Route erscheint nach dem Ende der Runde." }
        return "Keine brauchbaren GPS-Punkte"
    }
}

extension GassiDwell {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
