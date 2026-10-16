import MapKit
import SwiftUI

/// Route einer beendeten Runde auf großer Karte ausbessern (Issue #70). Die App schlägt Wegpunkte aus der Kartenlinie
/// vor; ziehen verschiebt einen Punkt, Antippen der Linie ergänzt einen, ein ausgewählter Punkt lässt sich löschen.
/// „An Wege ausrichten“ legt die ganze Route auf Apple-Karten-Fußwege. Kartenstil umschaltbar (Issue #75), die
/// GPS-Genauigkeitsgrenze der Runde per Regler (Issue #77). Gesichert wird erst mit „Sichern“; die Regeln (Rohpunkte
/// nur umlegen, Zeiten unverändert) liegen in `GassiRouteEditor`.
///
/// Nachzeichnen (Issue #62): derselbe Editor im Zeichenmodus auf leerer Karte. Antippen setzt den nächsten Punkt (auf
/// der Linie: fügt ihn dort ein), Punkte lassen sich ziehen und löschen, „An Wege ausrichten“ wie oben. „Sichern“ gibt
/// die Punkte an `onDrawingSave` (Formular „Runde nachtragen“ bzw. Speichern an einer vorhandenen Runde).
struct RouteCorrectionView: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(\.dismiss) private var dismiss
    /// Korrektur: die beim Öffnen gelesene Runde (Prüfstand beim Sichern). Zeichnen im Formular: nil.
    let walk: GassiWalk?
    private let duration: TimeInterval?
    private let onDrawingSave: (([GassiCoordinate]) -> Bool)?
    @State private var editor: GassiRouteEditor
    @State private var derived: Derived
    private let originalDistance: Double?
    @State private var selected: UUID?
    @State private var dragging: DragPreview?
    @State private var alignment: AlignmentProgress?
    @State private var alignTask: Task<Void, Never>?
    @State private var message: String?
    @State private var warning: String?
    @State private var showsFilter: Bool
    @State private var pendingAccuracy: Double?
    @State private var confirmingDiscard = false
    @State private var error: String?
    @State private var position: MapCameraPosition = .automatic
    @AppStorage("gassi.correction.mapStyle") private var mapStyle = CorrectionMapStyle.standard

    /// Aus dem Bearbeitungsstand berechnete Anzeige: Linie ohne Glättung (jeder Wegpunkt liegt darauf), Strecke wie im
    /// Rundenblatt, ausgeschlossene Punkte und Zählung für den Genauigkeitsregler.
    private struct Derived {
        var segments: [[CLLocationCoordinate2D]]
        var distance: Double?
        var excluded: [GassiRoutePoint]
        var kept: Int

        init(_ editor: GassiRouteEditor) {
            if editor.mode == .drawing {
                let line = editor.drawnCoordinates
                segments = line.count > 1 ? [line.map(\.clCoordinate)] : []
                distance = GassiDrawnRoute.distanceMeters(line)
                excluded = []
                kept = 0
                return
            }
            let route = editor.correctedRoute
            let accuracy = editor.state.maxAccuracyMeters
            segments = GassiRouteEditor.previewGeometry(of: route, maxAccuracyMeters: accuracy)
                .segments.map { $0.map(\.coordinate) }
            distance = route.estimatedGeometry(maxAccuracyMeters: accuracy).distanceMeters
            excluded = route.points.filter { $0.horizontalAccuracy > accuracy }
            kept = GassiRouteEditor.accuracyCounts(of: route, maxAccuracyMeters: accuracy).kept
        }
    }
    private struct DragPreview {
        let id: UUID
        var coordinate: CLLocationCoordinate2D
        var allowed: Bool
    }
    private struct AlignmentProgress {
        var done: Int
        let total: Int
    }
    /// Fingerabstand, innerhalb dessen ein Tipp einen Punkt bzw. die Linie trifft.
    private static let hitRadius: CGFloat = 30
    /// Ausgeschlossene Punkte auf der Karte höchstens (danach wird die Karte träge).
    private static let excludedMarkerLimit = 800

    init(walk: GassiWalk, route: GassiRoute) {
        self.walk = walk
        duration = walk.activeDuration(at: walk.endedAt ?? .now)
        onDrawingSave = nil
        let editor = GassiRouteEditor(route: route, maxAccuracyMeters: walk.effectiveRouteMaxAccuracyMeters)
        _editor = State(initialValue: editor)
        let derived = Derived(editor)
        _derived = State(initialValue: derived)
        _showsFilter = State(initialValue: editor.waypoints.isEmpty)
        originalDistance = derived.distance
    }

    /// Zeichnen (Issue #62): `points` = bisher gezeichnete Route (leer = neue), `duration` = Dauer der Runde.
    init(drawing points: [GassiCoordinate], walk: GassiWalk?, duration: TimeInterval?,
         onSave: @escaping ([GassiCoordinate]) -> Bool) {
        self.walk = walk
        self.duration = duration
        onDrawingSave = onSave
        let editor = GassiRouteEditor(drawing: points)
        _editor = State(initialValue: editor)
        let derived = Derived(editor)
        _derived = State(initialValue: derived)
        _showsFilter = State(initialValue: false)
        originalDistance = derived.distance
    }

    private var isDrawing: Bool { editor.mode == .drawing }
    private var canSave: Bool {
        editor.hasChanges && alignment == nil && (!isDrawing || editor.drawnCoordinates.count >= 2)
    }

    var body: some View {
        NavigationStack {
            Group {
                if editor.base.points.isEmpty && !isDrawing {
                    ContentUnavailableView("Keine Linie zum Korrigieren", systemImage: "map",
                        description: Text("Für diese Runde sind keine GPS-Punkte gespeichert."))
                } else {
                    map
                }
            }
            .safeAreaInset(edge: .bottom) { if !editor.base.points.isEmpty || isDrawing { bar } }
            .navigationTitle(isDrawing ? "Route nachzeichnen" : "Route korrigieren").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", systemImage: "xmark") {
                        if editor.hasChanges { confirmingDiscard = true } else { close() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", systemImage: "checkmark") { save() }
                        .disabled(!canSave)
                }
            }
            .confirmationDialog("Änderungen verwerfen?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                Button("Verwerfen", role: .destructive) { close() }
                Button("Weiter bearbeiten", role: .cancel) {}
            } message: {
                Text("Die Route bleibt, wie sie vorher war.")
            }
            .confirmationDialog("Wegpunkte neu vorschlagen?",
                                isPresented: Binding(get: { pendingAccuracy != nil }, set: { if !$0 { pendingAccuracy = nil } }),
                                titleVisibility: .visible) {
                Button("Neu vorschlagen") {
                    if let pendingAccuracy { applyAccuracy(pendingAccuracy) }
                    pendingAccuracy = nil
                }
                Button("Abbrechen", role: .cancel) { pendingAccuracy = nil }
            } message: {
                Text("Mit der neuen Grenze schlägt die App die Wegpunkte neu vor. Deine Änderungen an der Route entfallen; „Rückgängig“ holt sie zurück.")
            }
            .alert("Nicht gespeichert", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
        .interactiveDismissDisabled(editor.hasChanges)
        .onAppear(perform: placeDrawingCamera)
        .onChange(of: editor.state) {
            derived = Derived(editor)
            if let selected, !editor.waypoints.contains(where: { $0.id == selected }) { self.selected = nil }
        }
        .task(id: warning) {
            guard warning != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { warning = nil }
        }
    }

    // MARK: Karte

    private var map: some View {
        MapReader { proxy in
            Map(position: $position) {
                if isDrawing { UserAnnotation() }
                if showsFilter {
                    ForEach(derived.excluded.prefix(Self.excludedMarkerLimit), id: \.timestamp) { point in
                        Annotation("", coordinate: point.coordinate, anchor: .center) {
                            Circle().fill(.orange).stroke(.white, lineWidth: 1)
                                .frame(width: 7, height: 7)
                                .allowsHitTesting(false)
                        }
                        .annotationTitles(.hidden)
                    }
                }
                ForEach(derived.segments.indices, id: \.self) { i in
                    // Heller Rand, damit die Linie auch auf dem Luftbild erkennbar bleibt.
                    MapPolyline(coordinates: derived.segments[i])
                        .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                    MapPolyline(coordinates: derived.segments[i])
                        .stroke(.green, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }
                if let dragging {
                    let neighbors = editor.neighbors(of: dragging.id).map(\.clCoordinate)
                    MapPolyline(coordinates: neighbors.count == 2
                                ? [neighbors[0], dragging.coordinate, neighbors[1]]
                                : neighbors + [dragging.coordinate])
                        .stroke(dragging.allowed ? Color.green : Color.red,
                                style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [6, 5]))
                }
                ForEach(editor.waypoints) { waypoint in
                    let isDragged = dragging?.id == waypoint.id
                    Annotation("", coordinate: isDragged ? dragging!.coordinate : waypoint.coordinate.clCoordinate,
                               anchor: .center) {
                        WaypointHandle(selected: selected == waypoint.id, blocked: isDragged && !dragging!.allowed)
                            .onTapGesture { if alignment == nil { selected = selected == waypoint.id ? nil : waypoint.id } }
                            .highPriorityGesture(drag(waypoint.id, proxy: proxy))
                            .accessibilityLabel("Wegpunkt")
                            .accessibilityAddTraits(.isButton)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(mapStyle.style)
            .mapControls { MapCompass(); MapScaleView() }
            .onTapGesture(coordinateSpace: .local) { location in tap(at: location, proxy: proxy) }
            .overlay(alignment: .top) { warningBanner }
            .overlay(alignment: .topTrailing) { styleMenu }
        }
    }

    @ViewBuilder private var warningBanner: some View {
        if let warning {
            Label(warning, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(.red.gradient, in: .rect(cornerRadius: 14))
                .padding(.horizontal, 60).padding(.top, 10)
                .onTapGesture { self.warning = nil }
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private var styleMenu: some View {
        Menu {
            Picker("Kartenstil", selection: $mapStyle) {
                ForEach(CorrectionMapStyle.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
        } label: {
            Image(systemName: mapStyle.symbol)
                .font(.title3)
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: .rect(cornerRadius: 10))
        }
        .accessibilityLabel("Kartenstil")
        .padding(.trailing, 10).padding(.top, 60)
    }

    private func drag(_ id: UUID, proxy: MapProxy) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { value in
                guard alignment == nil, let c = proxy.convert(value.location, from: .global) else { return }
                selected = id
                let target = GassiCoordinate(latitude: c.latitude, longitude: c.longitude)
                dragging = DragPreview(id: id, coordinate: c, allowed: editor.canMove(id, to: target))
            }
            .onEnded { value in
                defer { dragging = nil }
                guard alignment == nil, let c = proxy.convert(value.location, from: .global) else { return }
                let target = GassiCoordinate(latitude: c.latitude, longitude: c.longitude)
                guard editor.canMove(id, to: target) else {
                    withAnimation {
                        warning = "Nicht verschoben: So weit schafft Rosie es in der gemessenen Zeit nicht (über 3 m/s). Den Nachbarpunkt zuerst mitziehen oder löschen."
                    }
                    return
                }
                message = nil
                warning = nil
                editor.move(id, to: target)
            }
    }

    /// Tipp auf die Karte: nahe einem Punkt nichts (der Punkt wählt sich selbst), nahe der Linie ein neuer Punkt,
    /// sonst Auswahl aufheben.
    private func tap(at location: CGPoint, proxy: MapProxy) {
        guard alignment == nil else { return }
        let nearPoint = editor.waypoints.contains { waypoint in
            guard let p = proxy.convert(waypoint.coordinate.clCoordinate, to: .local) else { return false }
            return hypot(p.x - location.x, p.y - location.y) < WaypointHandle.touchSize / 2
        }
        guard !nearPoint else { return }
        guard let c = proxy.convert(location, from: .local),
              let edge = proxy.convert(CGPoint(x: location.x + Self.hitRadius, y: location.y), from: .local) else { return }
        let tapped = GassiCoordinate(latitude: c.latitude, longitude: c.longitude)
        let tolerance = tapped.meters(to: GassiCoordinate(latitude: edge.latitude, longitude: edge.longitude))
        message = nil
        selected = editor.insert(near: tapped, maximumMeters: tolerance) ?? (isDrawing ? editor.append(tapped) : nil)
        if isDrawing && selected == nil {
            message = "Höchstens \(GassiDrawnRoute.maximumPoints.formatted()) Punkte."
        }
    }

    /// Zeichnen ohne Punkte: Karte am Startpunkt zu Hause, sonst am eigenen Standort (falls freigegeben).
    private func placeDrawingCamera() {
        guard isDrawing, editor.waypoints.isEmpty else { return }
        if let home = gassi.homePoint {
            position = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: home.latitude, longitude: home.longitude),
                latitudinalMeters: 800, longitudinalMeters: 800))
        } else {
            position = .userLocation(fallback: .automatic)
        }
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
            if showsFilter { filter }
            HStack(spacing: 0) {
                stat("Strecke", isDrawing ? GassiText.distance(derived.distance, approximate: true)
                                          : GassiText.distance(derived.distance))
                if !isDrawing || originalDistance != nil {
                    stat("Vorher", GassiText.distance(originalDistance, approximate: isDrawing))
                }
                stat("Dauer", duration.map(GassiText.duration) ?? "–")
            }
            HStack(spacing: 12) {
                Button("Rückgängig", systemImage: "arrow.uturn.backward") { message = nil; editor.undo() }
                    .disabled(!editor.canUndo || alignment != nil)
                Button("Wiederholen", systemImage: "arrow.uturn.forward") { message = nil; editor.redo() }
                    .disabled(!editor.canRedo || alignment != nil)
                if !isDrawing {
                    Button("GPS-Filter", systemImage: "slider.horizontal.3") { withAnimation { showsFilter.toggle() } }
                        .tint(showsFilter ? .accentColor : nil)
                }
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
                    .disabled(alignment != nil || editor.waypoints.count < 2)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
        }
        .padding(.horizontal).padding(.vertical, 12)
        .background(.bar)
    }

    /// Genauigkeitsregler (Issue #77): wirkt sofort auf Linie, Strecke und Zählung; gesichert wird er mit der Route.
    private var filter: some View {
        let accuracy = editor.state.maxAccuracyMeters
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Maximale GPS-Ungenauigkeit")
                Spacer()
                Text("\(Int(accuracy)) m").monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.subheadline)
            Slider(value: Binding(get: { accuracy }, set: requestAccuracy),
                   in: GassiRouteAccuracy.range, step: GassiRouteAccuracy.step) {
                Text("Maximale GPS-Ungenauigkeit")
            } minimumValueLabel: {
                Text("\(Int(GassiRouteAccuracy.range.lowerBound))").font(.caption2)
            } maximumValueLabel: {
                Text("\(Int(GassiRouteAccuracy.range.upperBound))").font(.caption2)
            }
            .disabled(alignment != nil)
            Text("GPS-Punkte: \(derived.kept) berücksichtigt · \(derived.excluded.count) ausgeschlossen (orange)")
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }

    private var hint: String {
        if isDrawing {
            if editor.waypoints.isEmpty { return "Karte antippen, um den Startpunkt zu setzen." }
            if let selected, editor.waypoints.contains(where: { $0.id == selected }) {
                return "Punkt ziehen zum Verschieben oder löschen."
            }
            return "Antippen setzt den nächsten Punkt, auf der Linie einen Zwischenpunkt. Punkte lassen sich ziehen."
        }
        if editor.waypoints.isEmpty {
            return "Bei \(Int(editor.state.maxAccuracyMeters)) m bleibt keine Linie. Grenze erhöhen, um ungenauere Punkte einzubeziehen."
        }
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

    /// Reglerbewegung: ohne Bearbeitungen sofort, sonst erst nach Nachfrage (die Wegpunkte werden neu vorgeschlagen).
    private func requestAccuracy(_ meters: Double) {
        guard GassiRouteAccuracy.clamped(meters) != editor.state.maxAccuracyMeters else { return }
        if editor.state.hasRouteEdits {
            pendingAccuracy = meters
        } else {
            applyAccuracy(meters)
        }
    }

    private func applyAccuracy(_ meters: Double) {
        message = nil
        warning = nil
        editor.setMaxAccuracy(meters)
    }

    private func align() {
        let requests = editor.alignmentRequests
        guard !requests.isEmpty else {
            message = "Die Abschnitte sind zu kurz zum Ausrichten."
            return
        }
        selected = nil
        message = nil
        warning = nil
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
        if let onDrawingSave {
            if onDrawingSave(editor.drawnCoordinates) { close() }
            else {
                error = gassi.error ?? "Die Route konnte nicht gespeichert werden."
                gassi.error = nil
            }
            return
        }
        guard let walk else { return }
        if gassi.saveCorrection(walk.id, editor: editor, baseWalk: walk) {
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

/// Kartenstil des Korrektur-Editors (Issue #75); Luftbilder zeigen Wege und Abzweigungen, die die Karte nicht kennt.
private enum CorrectionMapStyle: String, CaseIterable, Identifiable {
    case standard, hybrid, imagery
    var id: Self { self }

    var title: String {
        switch self {
        case .standard: "Karte"
        case .hybrid: "Hybrid"
        case .imagery: "Satellit"
        }
    }

    var symbol: String {
        switch self {
        case .standard: "map"
        case .hybrid: "map.circle"
        case .imagery: "globe.europe.africa"
        }
    }

    var style: MapStyle {
        switch self {
        case .standard: .standard(pointsOfInterest: .excludingAll)
        case .hybrid: .hybrid(pointsOfInterest: .excludingAll)
        case .imagery: .imagery
        }
    }
}

/// Griff eines Wegpunkts: kleiner Kreis, ausgewählt größer und gefüllt, rot solange er nicht dorthin passt;
/// Trefferfläche 44 pt.
private struct WaypointHandle: View {
    static let touchSize: CGFloat = 44
    let selected: Bool
    var blocked = false

    var body: some View {
        let color: Color = blocked ? .red : .green
        Circle()
            .fill(selected ? color : Color.white)
            .stroke(color, lineWidth: 3)
            .frame(width: selected ? 22 : 16, height: selected ? 22 : 16)
            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
            .frame(width: Self.touchSize, height: Self.touchSize)
            .contentShape(.circle)
    }
}

extension GassiCoordinate {
    var clCoordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

private extension GassiRoutePoint {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
