import MapKit
import SwiftUI

/// Route einer beendeten Runde auf großer Karte ausbessern (Issue #70). Die App schlägt Wegpunkte aus der Kartenlinie
/// vor; ziehen verschiebt einen Punkt, Antippen der Linie ergänzt einen, ein ausgewählter Punkt lässt sich löschen.
/// „An Wege ausrichten“ legt die ganze Route auf Apple-Karten-Fußwege. Gesichert wird erst mit „Sichern“; die
/// Regeln (Rohpunkte nur umlegen, Zeiten unverändert) liegen in `GassiRouteEditor`.
struct RouteCorrectionView: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(\.dismiss) private var dismiss
    let walk: GassiWalk
    @State private var editor: GassiRouteEditor
    @State private var preview: GassiEstimatedGeometry
    private let originalDistance: Double?
    @State private var selected: UUID?
    @State private var dragging: DragPreview?
    @State private var alignment: AlignmentProgress?
    @State private var alignTask: Task<Void, Never>?
    @State private var message: String?
    @State private var confirmingDiscard = false
    @State private var error: String?
    @State private var position: MapCameraPosition = .automatic

    private struct DragPreview {
        let id: UUID
        var coordinate: CLLocationCoordinate2D
    }
    private struct AlignmentProgress {
        var done: Int
        let total: Int
    }
    /// Fingerabstand, innerhalb dessen ein Tipp einen Punkt bzw. die Linie trifft.
    private static let hitRadius: CGFloat = 22

    init(walk: GassiWalk, route: GassiRoute) {
        self.walk = walk
        _editor = State(initialValue: GassiRouteEditor(route: route))
        _preview = State(initialValue: route.estimatedGeometry)
        originalDistance = route.estimatedDistanceMeters
    }

    var body: some View {
        NavigationStack {
            Group {
                if editor.waypoints.isEmpty {
                    ContentUnavailableView("Keine Linie zum Korrigieren", systemImage: "map",
                        description: Text("Die Route hat keine Punkte, die genau genug für die Karte sind."))
                } else {
                    map
                }
            }
            .safeAreaInset(edge: .bottom) { if !editor.waypoints.isEmpty { bar } }
            .navigationTitle("Route korrigieren").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", systemImage: "xmark") {
                        if editor.hasChanges { confirmingDiscard = true } else { close() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", systemImage: "checkmark") { save() }
                        .disabled(!editor.hasChanges || alignment != nil)
                }
            }
            .confirmationDialog("Änderungen verwerfen?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                Button("Verwerfen", role: .destructive) { close() }
                Button("Weiter bearbeiten", role: .cancel) {}
            } message: {
                Text("Die Route bleibt, wie sie vorher war.")
            }
            .alert("Nicht gespeichert", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
        .interactiveDismissDisabled(editor.hasChanges)
        .onChange(of: editor.state) { preview = editor.correctedRoute.estimatedGeometry }
    }

    // MARK: Karte

    private var map: some View {
        MapReader { proxy in
            Map(position: $position) {
                ForEach(preview.segments.indices, id: \.self) { i in
                    MapPolyline(coordinates: preview.segments[i].map(\.coordinate))
                        .stroke(.green, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }
                if let dragging {
                    let neighbors = editor.neighbors(of: dragging.id).map(\.clCoordinate)
                    MapPolyline(coordinates: neighbors.count == 2
                                ? [neighbors[0], dragging.coordinate, neighbors[1]]
                                : neighbors + [dragging.coordinate])
                        .stroke(.green, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [6, 5]))
                }
                ForEach(editor.waypoints) { waypoint in
                    Annotation("", coordinate: dragging?.id == waypoint.id ? dragging!.coordinate : waypoint.coordinate.clCoordinate,
                               anchor: .center) {
                        WaypointHandle(selected: selected == waypoint.id)
                            .onTapGesture { if alignment == nil { selected = selected == waypoint.id ? nil : waypoint.id } }
                            .highPriorityGesture(drag(waypoint.id, proxy: proxy))
                            .accessibilityLabel("Wegpunkt")
                            .accessibilityAddTraits(.isButton)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControls { MapCompass(); MapScaleView() }
            .onTapGesture(coordinateSpace: .local) { location in tap(at: location, proxy: proxy) }
        }
    }

    private func drag(_ id: UUID, proxy: MapProxy) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in
                guard alignment == nil, let c = proxy.convert(value.location, from: .global) else { return }
                selected = id
                dragging = DragPreview(id: id, coordinate: c)
            }
            .onEnded { value in
                defer { dragging = nil }
                guard alignment == nil, let c = proxy.convert(value.location, from: .global) else { return }
                let target = GassiCoordinate(latitude: c.latitude, longitude: c.longitude)
                guard editor.canMove(id, to: target) else {
                    message = "Nicht verschoben: Für die gemessene Zeit wäre der Weg zu weit (über 3 m/s)."
                    return
                }
                message = nil
                editor.move(id, to: target)
            }
    }

    /// Tipp auf die Karte: nahe einem Punkt nichts (der Punkt wählt sich selbst), nahe der Linie ein neuer Punkt,
    /// sonst Auswahl aufheben.
    private func tap(at location: CGPoint, proxy: MapProxy) {
        guard alignment == nil else { return }
        let nearPoint = editor.waypoints.contains { waypoint in
            guard let p = proxy.convert(waypoint.coordinate.clCoordinate, to: .local) else { return false }
            return hypot(p.x - location.x, p.y - location.y) < Self.hitRadius
        }
        guard !nearPoint else { return }
        guard let c = proxy.convert(location, from: .local),
              let edge = proxy.convert(CGPoint(x: location.x + Self.hitRadius, y: location.y), from: .local) else { return }
        let tapped = GassiCoordinate(latitude: c.latitude, longitude: c.longitude)
        let tolerance = tapped.meters(to: GassiCoordinate(latitude: edge.latitude, longitude: edge.longitude))
        message = nil
        selected = editor.insert(near: tapped, maximumMeters: tolerance)
    }

    // MARK: Leiste

    private var bar: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let alignment {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Wege werden gesucht … \(min(alignment.done + 1, alignment.total)) von \(alignment.total)")
                        .font(.footnote).monospacedDigit()
                    Spacer()
                    Button("Stopp") { alignTask?.cancel() }.font(.footnote)
                }
            } else {
                Text(message ?? hint).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 0) {
                stat("Strecke", GassiText.distance(preview.distanceMeters))
                stat("Vorher", GassiText.distance(originalDistance))
                stat("Dauer", GassiText.duration(walk.activeDuration(at: walk.endedAt ?? .now)))
            }
            HStack(spacing: 12) {
                Button("Rückgängig", systemImage: "arrow.uturn.backward") { message = nil; editor.undo() }
                    .disabled(!editor.canUndo || alignment != nil)
                Button("Wiederholen", systemImage: "arrow.uturn.forward") { message = nil; editor.redo() }
                    .disabled(!editor.canRedo || alignment != nil)
                Spacer()
                if let selected {
                    Button("Punkt löschen", systemImage: "trash", role: .destructive) {
                        message = nil
                        if editor.delete(selected) { self.selected = nil }
                    }
                    .disabled(!editor.canDelete(selected) || alignment != nil)
                }
                Button("An Wege ausrichten", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { align() }
                    .labelStyle(.titleAndIcon)
                    .disabled(alignment != nil)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
        }
        .padding(.horizontal).padding(.vertical, 12)
        .background(.bar)
    }

    private var hint: String {
        if let selected {
            return editor.canDelete(selected) ? "Punkt ziehen zum Verschieben oder löschen."
                : "Anfang und Ende lassen sich verschieben, aber nicht löschen."
        }
        return "Punkt ziehen zum Verschieben. Linie antippen für einen neuen Punkt."
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Aktionen

    private func align() {
        let requests = editor.alignmentRequests
        guard !requests.isEmpty else {
            message = "Die Abschnitte sind zu kurz zum Ausrichten."
            return
        }
        selected = nil
        message = nil
        alignment = AlignmentProgress(done: 0, total: requests.count)
        alignTask = Task {
            defer { alignment = nil; alignTask = nil }
            do {
                let result = try await GassiAlignment.paths(for: requests, router: AppleWalkingRouter()) { done in
                    alignment?.done = done
                }
                let aligned = editor.applyAlignment(result.paths)
                message = aligned == 0
                    ? "Apple Karten kennt hier keine passenden Fußwege. Die Route bleibt unverändert."
                    : "\(aligned) von \(result.requested) Abschnitten an Wege ausgerichtet. Rückgängig nimmt das zurück."
            } catch is CancellationError {
                message = "Ausrichten abgebrochen. Die Route bleibt unverändert."
            } catch {
                message = "Apple Karten ist nicht erreichbar (Internet nötig). Die Route bleibt unverändert."
            }
        }
    }

    private func save() {
        if gassi.saveCorrection(walk.id, editor: editor) {
            close()
        } else {
            error = gassi.error ?? "Die Korrektur konnte nicht gespeichert werden."
            gassi.error = nil
        }
    }

    private func close() {
        alignTask?.cancel()
        dismiss()
    }
}

/// Griff eines Wegpunkts: kleiner Kreis, ausgewählt größer und gefüllt; Trefferfläche 44 pt.
private struct WaypointHandle: View {
    let selected: Bool

    var body: some View {
        Circle()
            .fill(selected ? Color.green : Color.white)
            .stroke(Color.green, lineWidth: 3)
            .frame(width: selected ? 22 : 16, height: selected ? 22 : 16)
            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
            .frame(width: 44, height: 44)
            .contentShape(.circle)
    }
}

extension GassiCoordinate {
    var clCoordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

private extension GassiRoutePoint {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
