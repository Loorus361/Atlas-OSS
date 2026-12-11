import Foundation

/// Genauigkeitsgewichtete Glättung und Zickzack-Bereinigung für abgeleitete GPS-Routen.
///
/// Gespeicherte Rohpunkte bleiben immer unverändert; diese Ableitung wirkt ausschließlich auf Kartenlinie und Strecke
/// (`GassiRoute.estimatedGeometry` bei `toleranceMeters > 0`).
///
/// Vier Schritte je zusammenhängendem Lauf (in lokaler Meter-Ebene):
/// 1. 2D-Konstantgeschwindigkeits-Kalman-Filter mit Rauch-Tung-Striebel-Rückwärtsglättung (RTS) und quadratischer
///    Ausreißer-Abwertung: genauere Messungen (`horizontalAccuracy`) verankern die Linie deutlich stärker als ungenaue
///    Multipath-Sprünge (z. B. andere Straßenseite) und dämpfen hochfrequentes Zittern ohne Nachlauf.
/// 2. Zusammenfassen echter Stillstands-Wolken (≥ 90 s innerhalb des lokalen Genauigkeitsradius bei geringem
///    Nettofortschritt und niedriger Geradlinigkeit) auf ihren genauigkeitsgewichteten Schwerpunkt, damit langsames
///    Driften im Stand keine Scheinstrecke aufbaut, langsames stetiges Gehen aber erhalten bleibt.
/// 3. Douglas-Peucker-Vereinfachung auf den geglätteten Punkten (mit `0.6 × toleranceMeters`, da das Rohrauschen
///    bereits gedämpft ist).
/// 4. Entfernen verbleibender kurzer Hin-und-zurück-Falten (Z-Falten) und kurzer GPS-Stichsprünge innerhalb gedeckelter
///    Genauigkeitsgrenzen; echte Wendepunkte (Hin-und-Rückweg) und bewusste Abstecher bleiben erhalten.
enum GassiRouteSmoothing {
    /// Prozessrauschen (Beschleunigungs-Standardabweichung in m/s²): erlaubt zügige Ecken und echte Kehrtwenden,
    /// unterdrückt aber schnelle GPS-Sprünge beim langsamen Gehen.
    private static let accelerationSigma = 0.25
    /// 2D-Mahalanobis-Schwelle für quadratische Ausreißer-Abwertung der Messvarianz.
    private static let outlierThreshold = 2.0
    /// Umrechnung 2D-68%-Radius (`horizontalAccuracy`, Rayleigh) → 1D-Standardabweichung je Achse (~1.515).
    private static let accuracyToAxisSigma = 1.5
    /// Untere/obere Grenze für 1D-Messrauschen in Metern (verhindert singuläre Varianz bei 0 m und Überglättung bei
    /// hohen Runden-Genauigkeitsgrenzen bis 100 m).
    private static let minimumAxisSigma = 2.0
    private static let maximumAxisSigma = 18.0
    /// Anfangsunsicherheit der Geschwindigkeit in m/s (hält den Start auf geraden Strecken verzerrungsfrei).
    private static let initialVelocitySigma = 2.0

    /// Mindestdauer einer Stillstands-Wolke, bevor Drift auf den Schwerpunkt zusammengezogen wird.
    private static let dwellMinimumDuration: TimeInterval = 90.0
    /// Höchstes Netto-Tempo einer Stillstands-Wolke in m/s.
    private static let dwellMaxNetSpeed = 0.20
    /// Höchste Geradlinigkeit (`Nettoabstand / geglättete Weglänge`), damit langsames gerichtetes Gehen erhalten bleibt.
    private static let dwellMaxStraightness = 0.35
    /// Mindeststreuung der Rohpunkte, damit feste Haltepunkte (z. B. Startpunkt zu Hause) unangetastet bleiben.
    private static let dwellMinimumRawSpread = 1.0
    private static let dwellMinimumRadius = 7.0
    private static let dwellMaximumRadius = 18.0
    private static let dwellAccuracyRadiusFactor = 1.15

    /// Nach der RTS-Glättung genügt eine engere RDP-Toleranz, um Kurven und Straßenseite sauber zu halten.
    private static let rdpToleranceScale = 0.6

    /// Grenzen beim Bereinigen von Z-Falten (~110°) und kurzen Stichsprüngen (120°).
    private static let foldTurnCosine = -0.34
    private static let forwardAlignmentCosine = 0.34
    private static let foldMaximumLegMeters = 25.0
    private static let spikeTurnCosine = -0.5
    private static let spikeMaximumLegMeters = 20.0
    /// Ein einzelner Stichsprung gilt nur dann als GPS-Ausreißer, wenn er kurz ist oder von sehr wenigen Messungen getragen wird.
    private static let spikeBriefDuration: TimeInterval = 30.0
    private static let spikeSparseLegSamples = 2

    private struct Vertex {
        var timestamp: Date
        var x: Double
        var y: Double
        var accuracy: Double
        var segmentID: UUID
        var sourceIndex: Int
    }

    static func smooth(_ run: [GassiRoutePoint], toleranceMeters: Double) -> [GassiRoutePoint] {
        guard run.count > 2, toleranceMeters.isFinite, toleranceMeters > 0 else { return run }
        let origin = GassiCoordinate(run[0])
        let kx = cos(origin.latitude * .pi / 180) * 111_320
        // Nahe den Polen oder über die Datumsgrenze ist die ebene Näherung ungeeignet: Rückfall auf RDP.
        guard kx.magnitude >= 1e-6,
              run.allSatisfy({ abs($0.longitude - origin.longitude) <= 180 }) else {
            return GassiRoute.simplify(run, toleranceMeters: toleranceMeters)
        }

        let plane = GassiPlane(origin: origin)
        let n = run.count
        var ts = [Double](repeating: 0, count: n)
        var rawX = [Double](repeating: 0, count: n)
        var rawY = [Double](repeating: 0, count: n)
        var accs = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let p = run[i]
            let xy = plane.xy(GassiCoordinate(p))
            ts[i] = p.timestamp.timeIntervalSince1970
            rawX[i] = xy.x
            rawY[i] = xy.y
            accs[i] = max(0, p.horizontalAccuracy)
        }

        let (smoothX, smoothY) = kalmanRTS(ts: ts, xs: rawX, ys: rawY, accuracies: accs)
        let (cleanX, cleanY) = collapseDwells(ts: ts, rawX: rawX, rawY: rawY,
                                              xs: smoothX, ys: smoothY, accuracies: accs)

        var vertices: [Vertex] = []
        vertices.reserveCapacity(n)
        for i in 0..<n {
            vertices.append(Vertex(timestamp: run[i].timestamp, x: cleanX[i], y: cleanY[i],
                                   accuracy: accs[i], segmentID: run[i].segmentID, sourceIndex: i))
        }

        let simplified = simplify(vertices, toleranceMeters: toleranceMeters * rdpToleranceScale)
        let pruned = pruneReversals(simplified, toleranceMeters: toleranceMeters)
        return pruned.map { vertex in
            let coord = plane.coordinate(x: vertex.x, y: vertex.y)
            let lat = min(90, max(-90, coord.latitude))
            let lon = min(180, max(-180, coord.longitude))
            return GassiRoutePoint(timestamp: vertex.timestamp, latitude: lat, longitude: lon,
                                   horizontalAccuracy: vertex.accuracy, segmentID: vertex.segmentID)
        }
    }

    // MARK: 1. 2D-Kalman-Filter + RTS-Rückwärtsglättung

    private static func axisSigma(for accuracy: Double) -> Double {
        min(maximumAxisSigma, max(minimumAxisSigma, accuracy / accuracyToAxisSigma))
    }

    private static func kalmanRTS(ts: [Double], xs: [Double], ys: [Double],
                                  accuracies: [Double]) -> ([Double], [Double]) {
        let n = ts.count
        guard n > 2 else { return (xs, ys) }
        let q = accelerationSigma * accelerationSigma

        var xf = [Double](repeating: 0, count: n)
        var yf = [Double](repeating: 0, count: n)
        var vxf = [Double](repeating: 0, count: n)
        var vyf = [Double](repeating: 0, count: n)
        var xp = [Double](repeating: 0, count: n)
        var yp = [Double](repeating: 0, count: n)
        var vxp = [Double](repeating: 0, count: n)
        var vyp = [Double](repeating: 0, count: n)
        var p00f = [Double](repeating: 0, count: n)
        var p01f = [Double](repeating: 0, count: n)
        var p11f = [Double](repeating: 0, count: n)
        var p00p = [Double](repeating: 0, count: n)
        var p01p = [Double](repeating: 0, count: n)
        var p11p = [Double](repeating: 0, count: n)

        let sigma0 = axisSigma(for: accuracies[0])
        xf[0] = xs[0]
        yf[0] = ys[0]
        p00f[0] = sigma0 * sigma0
        p11f[0] = initialVelocitySigma * initialVelocitySigma

        for k in 1..<n {
            let dt = max(1e-3, ts[k] - ts[k - 1])
            let xPred = xf[k - 1] + vxf[k - 1] * dt
            let yPred = yf[k - 1] + vyf[k - 1] * dt
            let vxPred = vxf[k - 1]
            let vyPred = vyf[k - 1]

            let dt2 = dt * dt
            let dt3 = dt2 * dt
            let a00 = p00f[k - 1] + 2 * dt * p01f[k - 1] + dt2 * p11f[k - 1] + q * dt3 / 3
            let a01 = p01f[k - 1] + dt * p11f[k - 1] + q * dt2 / 2
            let a11 = p11f[k - 1] + q * dt

            xp[k] = xPred; yp[k] = yPred; vxp[k] = vxPred; vyp[k] = vyPred
            p00p[k] = a00; p01p[k] = a01; p11p[k] = a11

            let sigma = axisSigma(for: accuracies[k])
            var r = sigma * sigma
            let ix = xs[k] - xPred
            let iy = ys[k] - yPred
            let sNominal = a00 + r
            if sNominal > 0 {
                let mahalanobis = hypot(ix, iy) / sqrt(sNominal)
                if mahalanobis > outlierThreshold {
                    let scale = mahalanobis / outlierThreshold
                    r *= scale * scale
                }
            }
            let s = a00 + r
            let k0 = a00 / s
            let k1 = a01 / s

            xf[k] = xPred + k0 * ix
            yf[k] = yPred + k0 * iy
            vxf[k] = vxPred + k1 * ix
            vyf[k] = vyPred + k1 * iy
            p00f[k] = (1 - k0) * a00
            p01f[k] = (1 - k0) * a01
            p11f[k] = a11 - k1 * a01
        }

        var xsSmooth = [Double](repeating: 0, count: n)
        var ysSmooth = [Double](repeating: 0, count: n)
        var vxsSmooth = [Double](repeating: 0, count: n)
        var vysSmooth = [Double](repeating: 0, count: n)
        xsSmooth[n - 1] = xf[n - 1]
        ysSmooth[n - 1] = yf[n - 1]
        vxsSmooth[n - 1] = vxf[n - 1]
        vysSmooth[n - 1] = vyf[n - 1]

        for k in stride(from: n - 2, through: 0, by: -1) {
            let dt = max(1e-3, ts[k + 1] - ts[k])
            let b00 = p00f[k] + dt * p01f[k]
            let b01 = p01f[k]
            let b10 = p01f[k] + dt * p11f[k]
            let b11 = p11f[k]
            let c00 = p00p[k + 1]
            let c01 = p01p[k + 1]
            let c11 = p11p[k + 1]
            let det = c00 * c11 - c01 * c01
            guard det > 1e-12 else {
                xsSmooth[k] = xf[k]; ysSmooth[k] = yf[k]
                vxsSmooth[k] = vxf[k]; vysSmooth[k] = vyf[k]
                continue
            }
            let inv00 = c11 / det
            let inv01 = -c01 / det
            let inv11 = c00 / det
            let g00 = b00 * inv00 + b01 * inv01
            let g01 = b00 * inv01 + b01 * inv11
            let g10 = b10 * inv00 + b11 * inv01
            let g11 = b10 * inv01 + b11 * inv11

            let dx = xsSmooth[k + 1] - xp[k + 1]
            let dvx = vxsSmooth[k + 1] - vxp[k + 1]
            let dy = ysSmooth[k + 1] - yp[k + 1]
            let dvy = vysSmooth[k + 1] - vyp[k + 1]
            xsSmooth[k] = xf[k] + g00 * dx + g01 * dvx
            ysSmooth[k] = yf[k] + g00 * dy + g01 * dvy
            vxsSmooth[k] = vxf[k] + g10 * dx + g11 * dvx
            vysSmooth[k] = vyf[k] + g10 * dy + g11 * dvy
        }

        guard xsSmooth.allSatisfy(\.isFinite), ysSmooth.allSatisfy(\.isFinite) else { return (xs, ys) }
        return (xsSmooth, ysSmooth)
    }

    // MARK: 2. Stillstands-Wolken zusammenfassen

    private static func collapseDwells(ts: [Double], rawX: [Double], rawY: [Double],
                                       xs: [Double], ys: [Double], accuracies: [Double]) -> ([Double], [Double]) {
        let n = ts.count
        guard n > 2 else { return (xs, ys) }
        var outX = xs
        var outY = ys
        var i = 0
        while i < n {
            let s0 = max(3.0, accuracies[i])
            var wSum = 1.0 / (s0 * s0)
            var cx = xs[i]
            var cy = ys[i]
            var minX = xs[i], maxX = xs[i]
            var minY = ys[i], maxY = ys[i]
            var accSum = accuracies[i]
            var pathLength = 0.0
            var count = 1
            var j = i + 1
            while j < n {
                let radius = min(dwellMaximumRadius,
                                 max(dwellMinimumRadius, (accSum / Double(count)) * dwellAccuracyRadiusFactor))
                let nextMinX = min(minX, xs[j]), nextMaxX = max(maxX, xs[j])
                let nextMinY = min(minY, ys[j]), nextMaxY = max(maxY, ys[j])
                // Geglättete Position im Radius und streng begrenzter Cluster-Durchmesser:
                // Echtes langsames Weitergehen wird nicht verschluckt.
                guard hypot(xs[j] - cx, ys[j] - cy) <= radius,
                      max(nextMaxX - nextMinX, nextMaxY - nextMinY) <= 2 * radius else { break }
                let sj = max(3.0, accuracies[j])
                let wj = 1.0 / (sj * sj)
                let nextWeight = wSum + wj
                cx = (cx * wSum + xs[j] * wj) / nextWeight
                cy = (cy * wSum + ys[j] * wj) / nextWeight
                wSum = nextWeight
                minX = nextMinX; maxX = nextMaxX
                minY = nextMinY; maxY = nextMaxY
                pathLength += hypot(xs[j] - xs[j - 1], ys[j] - ys[j - 1])
                accSum += accuracies[j]
                count += 1
                j += 1
            }
            let last = j - 1
            let duration = ts[last] - ts[i]
            let netDisplacement = hypot(xs[last] - xs[i], ys[last] - ys[i])
            if count >= 3, duration >= dwellMinimumDuration,
               (netDisplacement / duration) < dwellMaxNetSpeed {
                // Streuung ohne den letzten Grenzpunkt prüfen, damit ein fester Haltepunkt am Start
                // (z. B. Startpunkt zu Hause) nicht durch den ersten Weggehpunkt verschoben wird.
                var rawSpread = 0.0
                for k in (i + 1)..<last {
                    rawSpread = max(rawSpread, hypot(rawX[k] - rawX[i], rawY[k] - rawY[i]))
                }
                if rawSpread <= dwellMinimumRawSpread {
                    // Punktfolge ohne Roh-Streuung (z. B. identische Punkte / Haltepunkte) linear überspringen.
                    i = max(i + 1, last)
                    continue
                }
                // Nur ungerichtetes Driften zusammenziehen; langsames stetiges Gehen hat hohe Geradlinigkeit.
                if pathLength > 0, (netDisplacement / pathLength) < dwellMaxStraightness {
                    for k in i...last {
                        outX[k] = cx
                        outY[k] = cy
                    }
                    i = last + 1
                    continue
                }
            }
            i += 1
        }
        return (outX, outY)
    }

    // MARK: 3. Douglas-Peucker in lokaler Meter-Ebene

    private static func simplify(_ vertices: [Vertex], toleranceMeters: Double) -> [Vertex] {
        guard vertices.count > 2 else { return vertices }
        var keep = [Bool](repeating: false, count: vertices.count)
        keep[0] = true
        keep[vertices.count - 1] = true
        var stack = [(0, vertices.count - 1)]
        while let (first, last) = stack.popLast() {
            var maxDistance = -1.0
            var index = first
            for i in (first + 1)..<last {
                let d = perpendicularDistance(vertices[i], start: vertices[first], end: vertices[last])
                if d > maxDistance {
                    maxDistance = d
                    index = i
                }
            }
            if maxDistance > toleranceMeters {
                keep[index] = true
                stack.append((first, index))
                stack.append((index, last))
            }
        }
        return zip(vertices, keep).compactMap { $1 ? $0 : nil }
    }

    private static func perpendicularDistance(_ p: Vertex, start s: Vertex, end e: Vertex) -> Double {
        perpendicularDistance(x: p.x, y: p.y, sx: s.x, sy: s.y, ex: e.x, ey: e.y)
    }

    private static func perpendicularDistance(x: Double, y: Double,
                                              sx: Double, sy: Double,
                                              ex: Double, ey: Double) -> Double {
        let px = x - sx, py = y - sy
        let bx = ex - sx, by = ey - sy
        let length = bx * bx + by * by
        if length == 0 { return hypot(px, py) }
        let t = max(0, min(1, (px * bx + py * by) / length))
        return hypot(px - t * bx, py - t * by)
    }

    // MARK: 4. Hin-und-zurück-Falten (Z-Falten) und kurze Stichsprünge bereinigen

    private static func pruneReversals(_ input: [Vertex], toleranceMeters: Double) -> [Vertex] {
        var pts = input
        var changed = true
        while changed, pts.count >= 3 {
            changed = false
            // Z-Falte A → B → C → D: kurzer Rücksprung B → C bei anschließender Fortsetzung in ursprünglicher Richtung.
            var i = 0
            while i + 3 < pts.count {
                let a = pts[i], b = pts[i + 1], c = pts[i + 2], d = pts[i + 3]
                let v1x = b.x - a.x, v1y = b.y - a.y
                let v2x = c.x - b.x, v2y = c.y - b.y
                let v3x = d.x - c.x, v3y = d.y - c.y
                let l1 = hypot(v1x, v1y), l2 = hypot(v2x, v2y), l3 = hypot(v3x, v3y)
                if l1 > 0, l2 > 0, l3 > 0 {
                    let cos1 = (v1x * v2x + v1y * v2y) / (l1 * l2)
                    let cos2 = (v2x * v3x + v2y * v3y) / (l2 * l3)
                    let cosForward = (v1x * v3x + v1y * v3y) / (l1 * l3)
                    let limit = min(foldMaximumLegMeters, max(min(toleranceMeters, 15.0), 1.3 * max(b.accuracy, c.accuracy)))
                    if cos1 < foldTurnCosine, cos2 < foldTurnCosine, cosForward > forwardAlignmentCosine, l2 <= limit {
                        let mx = (b.x + c.x) / 2
                        let my = (b.y + c.y) / 2
                        if perpendicularDistance(x: mx, y: my, sx: a.x, sy: a.y, ex: d.x, ey: d.y) <= max(min(toleranceMeters, 12.0), 10.0) {
                            pts.removeSubrange((i + 1)...(i + 2))
                        } else {
                            let midTime = b.timestamp.addingTimeInterval(c.timestamp.timeIntervalSince(b.timestamp) / 2)
                            let mid = Vertex(timestamp: midTime, x: mx, y: my,
                                             accuracy: min(b.accuracy, c.accuracy), segmentID: b.segmentID,
                                             sourceIndex: (b.sourceIndex + c.sourceIndex) / 2)
                            pts.replaceSubrange((i + 1)...(i + 2), with: [mid])
                        }
                        changed = true
                        continue
                    }
                }
                i += 1
            }
            // Kurzer Stichsprung A → B → C: scharfe Kehrtwende nur entfernen, wenn sie innerhalb gedeckelter
            // GPS-Genauigkeit liegt UND kurz bzw. kaum durch Rohmessungen gestützt ist (echte Hin-und-Rückwege bleiben).
            i = 0
            while i + 2 < pts.count {
                let a = pts[i], b = pts[i + 1], c = pts[i + 2]
                let v1x = b.x - a.x, v1y = b.y - a.y
                let v2x = c.x - b.x, v2y = c.y - b.y
                let l1 = hypot(v1x, v1y), l2 = hypot(v2x, v2y)
                if l1 > 0, l2 > 0 {
                    let cosAngle = (v1x * v2x + v1y * v2y) / (l1 * l2)
                    let limit = min(spikeMaximumLegMeters, b.accuracy)
                    let briefOrSparse = c.timestamp.timeIntervalSince(a.timestamp) <= spikeBriefDuration
                        || min(b.sourceIndex - a.sourceIndex, c.sourceIndex - b.sourceIndex) <= spikeSparseLegSamples
                    if cosAngle < spikeTurnCosine, max(l1, l2) <= limit, briefOrSparse {
                        pts.remove(at: i + 1)
                        changed = true
                        continue
                    }
                }
                i += 1
            }
        }
        return pts
    }
}
