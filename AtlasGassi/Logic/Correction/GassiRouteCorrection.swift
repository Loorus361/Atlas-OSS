import Foundation

/// Berechnet aus der unveränderten Route und dem Bearbeitungsstand die korrigierte Route (Issue #70).
///
/// Regeln: Kein Rohpunkt wird gelöscht und keine Messzeit verändert. Rohpunkte veränderter Abschnitte werden auf die
/// neue Linie umgelegt und gelten danach als genau. Neue Punkte (Ecken eines Fußwegs) bekommen zwischen ihren
/// Nachbarn interpolierte, streng steigende Zeiten mit mindestens 1 ms Abstand.
enum GassiRouteCorrection {
    /// Genauigkeit umgelegter und neuer Punkte; darf die kleinste Genauigkeitsgrenze (`GassiRouteAccuracy.range`) nicht
    /// überschreiten, damit sie immer zur Kartenlinie zählen.
    static let correctedAccuracyMeters = 5.0
    /// Tempo, das beim Umlegen zwischen zwei Punkten höchstens entstehen soll (Anzeigefilter: 3 m/s).
    static let placementMaxSpeed = 2.5

    static func correctedRoute(base: GassiRoute, state: GassiRouteEditState) -> GassiRoute {
        let pristine = (base.points + state.addedPoints).sorted { $0.timestamp < $1.timestamp }
        var index: [Date: Int] = [:]
        for (i, point) in pristine.enumerated() { index[point.timestamp] = i }
        var output = pristine
        var inserted: [GassiRoutePoint] = []
        for chain in state.chains {
            for (k, shape) in chain.sections.enumerated() where !shape.isOriginal {
                let a = chain.waypoints[k], b = chain.waypoints[k + 1]
                guard let ia = index[a.time], let ib = index[b.time], ia < ib else { continue }
                let members = (ia...ib).filter { pristine[$0].segmentID == chain.segmentID }
                let section = members.map { pristine[$0] }
                let line: [GassiCoordinate]
                if case .path(let path) = shape, path.count > 1 { line = path } else { line = [a.coordinate, b.coordinate] }
                let fractions = placementFractions(section, lineLength: GassiPolyline.length(line),
                                                   maxAccuracyMeters: state.maxAccuracyMeters)
                for (j, i) in members.enumerated() {
                    guard let c = GassiPolyline.coordinate(line, at: fractions[j]) else { continue }
                    output[i] = moved(pristine[i], to: c)
                }
                if case .path = shape, line.count > 2 {
                    inserted += vertexPoints(line, section: section, fractions: fractions, segmentID: chain.segmentID)
                }
            }
            // Wegpunkte liegen immer genau auf ihrem Rohpunkt.
            for waypoint in chain.waypoints {
                guard let i = index[waypoint.time], GassiCoordinate(output[i]) != waypoint.coordinate else { continue }
                output[i] = moved(pristine[i], to: waypoint.coordinate)
            }
        }
        let room = max(0, GassiRoute.maximumPoints - output.count)
        var route = base
        route.points = (output + inserted.prefix(room)).sorted { $0.timestamp < $1.timestamp }
        return route
    }

    private static func moved(_ point: GassiRoutePoint, to c: GassiCoordinate) -> GassiRoutePoint {
        GassiRoutePoint(timestamp: point.timestamp, latitude: c.latitude, longitude: c.longitude,
                        horizontalAccuracy: min(point.horizontalAccuracy, correctedAccuracyMeters),
                        segmentID: point.segmentID)
    }

    /// Längenanteile (0…1) der Abschnittspunkte auf der neuen Linie.
    ///
    /// Grundlage ist das Lot auf die alte Verbindung der beiden Endpunkte (nur vorwärts): So bleiben Punkte, an denen
    /// Rosie gestanden hat, beieinander, und „Verweilt“ wird weiter erkannt. Entstünde dabei zwischen zwei Punkten ein
    /// Tempo über `placementMaxSpeed` (z. B. nach starkem Verlängern), wird dieser Schritt begrenzt und der Rest auf
    /// die übrigen Bewegungsschritte verteilt; Stehzeiten bekommen nur dann Strecke, wenn es anders nicht geht. So
    /// verwirft die Kartenlinie keine umgelegten Punkte als zu schnell.
    static func placementFractions(_ section: [GassiRoutePoint], lineLength: Double,
                                   maxAccuracyMeters: Double = GassiRouteAccuracy.standard) -> [Double] {
        guard section.count > 1, let first = section.first, let last = section.last else { return section.map { _ in 0 } }
        let span = last.timestamp.timeIntervalSince(first.timestamp)
        let time = section.map { span > 0 ? $0.timestamp.timeIntervalSince(first.timestamp) / span : 0 }
        let a = GassiCoordinate(first), b = GassiCoordinate(last)
        var along = time
        if a.meters(to: b) >= 1 {
            // Fortschritt nur aus Punkten, die auch die Kartenlinie verwendet; ungenaue Punkte liegen zeitlich
            // dazwischen. So verteilen abdriftende Messungen eine Stehzeit nicht über die Strecke.
            let plane = GassiPlane(origin: a)
            let last = section.count - 1
            let reliable = section.indices.filter {
                $0 == 0 || $0 == last || section[$0].horizontalAccuracy <= maxAccuracyMeters
            }
            var reached = 0.0
            var known: [Int: Double] = [:]
            for i in reliable {
                reached = i == 0 ? 0 : i == last ? 1 : max(reached, plane.project(GassiCoordinate(section[i]), from: a, to: b).fraction)
                known[i] = reached
            }
            var previous = 0
            for i in section.indices {
                if let value = known[i] { along[i] = value; previous = i; continue }
                let next = reliable.first { $0 > i }!
                let span = section[next].timestamp.timeIntervalSince(section[previous].timestamp)
                let share = span > 0 ? section[i].timestamp.timeIntervalSince(section[previous].timestamp) / span : 0
                along[i] = known[previous]! + (known[next]! - known[previous]!) * share
            }
        }
        along[0] = 0
        along[along.count - 1] = 1
        let hops = section.count - 1
        var step = (0..<hops).map { along[$0 + 1] - along[$0] }
        let cap = (0..<hops).map { i -> Double in
            let dt = section[i + 1].timestamp.timeIntervalSince(section[i].timestamp)
            return lineLength > 0 ? placementMaxSpeed * max(0, dt) / lineLength : .infinity
        }
        // Ohne Lösung (Abschnitt im Mittel zu schnell) gleichmäßig über die Zeit.
        guard cap.reduce(0, +) >= 1 else { return time }
        var fixed = [Bool](repeating: false, count: hops)
        for _ in 0...hops {
            var changed = false
            for i in 0..<hops where !fixed[i] && step[i] > cap[i] {
                step[i] = cap[i]; fixed[i] = true; changed = true
            }
            guard changed else { break }
            let fixedSum = (0..<hops).filter { fixed[$0] }.reduce(0) { $0 + step[$1] }
            let freeSum = (0..<hops).filter { !fixed[$0] }.reduce(0) { $0 + step[$1] }
            let remaining = 1 - fixedSum
            if freeSum > 0 {
                for i in 0..<hops where !fixed[i] { step[i] *= remaining / freeSum }
            } else {
                // Nur noch Stehzeiten frei: Rest nach freier Kapazität verteilen.
                let room = (0..<hops).reduce(0) { $0 + cap[$1] - step[$1] }
                guard room > 0 else { return time }
                for i in 0..<hops { step[i] += (cap[i] - step[i]) * remaining / room }
                break
            }
        }
        var result = [0.0]
        for d in step { result.append(min(1, result.last! + d)) }
        result[result.count - 1] = 1
        return result
    }

    /// Neue Punkte an den Ecken eines Fußwegs, damit die abgeleitete Linie dem Weg folgt.
    static func vertexPoints(_ line: [GassiCoordinate], section: [GassiRoutePoint], fractions: [Double],
                             segmentID: UUID) -> [GassiRoutePoint] {
        let corners = GassiPolyline.vertexFractions(line)
        var result: [GassiRoutePoint] = []
        var hop = 1
        for j in 1..<(line.count - 1) {
            let phi = corners[j]
            while hop < section.count {
                let f0 = fractions[hop - 1], f1 = fractions[hop]
                if f0 < f1, f0 <= phi, phi <= f1 { break }
                hop += 1
            }
            guard hop < section.count else { break }
            let before = section[hop - 1].timestamp, after = section[hop].timestamp
            let share = (phi - fractions[hop - 1]) / (fractions[hop] - fractions[hop - 1])
            let earliest = max(before, result.last?.timestamp ?? before)
            guard let time = GassiTimeInterpolation.time(between: earliest, and: after,
                     at: before.addingTimeInterval(after.timeIntervalSince(before) * share)) else { continue }
            result.append(GassiRoutePoint(timestamp: time, latitude: line[j].latitude, longitude: line[j].longitude,
                                          horizontalAccuracy: correctedAccuracyMeters, segmentID: segmentID))
        }
        return result
    }
}

/// Zeiten neuer Punkte: auf volle Millisekunden gerundet und mit mindestens `GassiRoute.minimumPointInterval`
/// Abstand zu beiden Nachbarn; ohne Platz kein Punkt.
enum GassiTimeInterpolation {
    static func time(between before: Date, and after: Date, at target: Date) -> Date? {
        // 1 µs Reserve gegen Rundungsreste großer Sekundenwerte.
        let gap = GassiRoute.minimumPointInterval + 0.000_001
        let low = before.timeIntervalSince1970 + gap, high = after.timeIntervalSince1970 - gap
        guard low <= high else { return nil }
        let clamped = min(max(target.timeIntervalSince1970, low), high)
        let rounded = (clamped * 1000).rounded() / 1000
        if rounded >= low, rounded <= high { return Date(timeIntervalSince1970: rounded) }
        // Rundung hätte den Mindestabstand unterschritten: zur Mitte hin runden, sonst ungerundet lassen.
        let inward = rounded < low ? (clamped * 1000).rounded(.up) / 1000 : (clamped * 1000).rounded(.down) / 1000
        return Date(timeIntervalSince1970: (inward >= low && inward <= high) ? inward : clamped)
    }
}
