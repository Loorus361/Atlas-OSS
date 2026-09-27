import MapKit
import SwiftUI

/// Karte einer Runde mit der abgeleiteten Route, Start- und Endpunkt. Nur zum Ansehen: Die Karte fängt kein
/// Scrollen ab, damit die Seite darüber scrollbar bleibt.
struct GassiRouteMap: View {
    let walk: GassiWalk
    let segments: [[CLLocationCoordinate2D]]

    var body: some View {
        if segments.isEmpty {
            RoundedRectangle(cornerRadius: 10).fill(Palette.fill)
                .overlay {
                    Label(placeholder, systemImage: "map").font(.callout).foregroundStyle(Palette.muted)
                        .multilineTextAlignment(.center).padding()
                }
        } else {
            Map(initialPosition: .automatic, interactionModes: []) {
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
