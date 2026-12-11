import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Vision

/// Belege einlesen auf Mac und iPhone (#82): Bilder oder PDF, Texterkennung auf dem Gerät (Vision). Fotos und Dateien
/// werden nicht gespeichert; nur die erkannten Zeilen gehen an `HealthInvoiceParser`.
enum HealthTextReader {
    private static let maxDimension = 4096

    struct Scan: Sendable {
        var lines: [String] = []
        var pagesWithoutText: [Int] = []

        func note(for draft: HealthInvoiceDraft) -> String {
            let count = draft.positions.count
            let summary = count == 0 && draft.total == nil
                ? "Keine Beträge erkannt. Bitte von Hand eintragen."
                : "Aus dem Beleg vorbefüllt: \(count == 1 ? "1 Position" : "\(count) Positionen"). Bitte prüfen."
            guard !pagesWithoutText.isEmpty else { return summary }
            let pages = pagesWithoutText.map(String.init).joined(separator: ", ")
            let label = pagesWithoutText.count == 1 ? "Seite" : "den Seiten"
            return "Auf \(label) \(pages) wurde kein Text erkannt. \(summary)"
        }
    }

    /// Das nächste Bild wird erst nach Abschluss der Texterkennung geladen. Bei einem Fehler
    /// gelangt kein unvollständiger Text zur Rechnung. Die Kamera liefert Bilder auf dem MainActor.
    static func scan(pageCount: Int, isolation: isolated (any Actor)? = #isolation,
                      image: (Int) -> CGImage?) async throws -> Scan {
        guard pageCount > 0 else { throw HealthError.invalid("Der Beleg enthält keine Seiten.") }
        var result = Scan()
        for index in 0..<pageCount {
            try Task.checkCancellation()
            do {
                guard let page = autoreleasepool(invoking: { image(index) }) else {
                    throw HealthError.invalid("Das Bild lässt sich nicht öffnen.")
                }
                let text = try await recognize(page)
                if text.isEmpty { result.pagesWithoutText.append(index + 1) }
                result.lines.append(contentsOf: text)
            } catch {
                try Task.checkCancellation()
                throw HealthError.invalid("Seite \(index + 1) von \(pageCount) konnte nicht gelesen werden. \(error.localizedDescription) Der Beleg wurde nicht übernommen.")
            }
        }
        try Task.checkCancellation()
        guard !result.lines.isEmpty else {
            throw HealthError.invalid("Auf dem gesamten Beleg wurde kein Text erkannt. Der Beleg wurde nicht übernommen.")
        }
        return result
    }

    @concurrent
    private static func recognize(_ image: CGImage) async throws -> [String] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = [Locale.Language(identifier: "de-DE")]
        request.usesLanguageCorrection = true
        let observations = try await request.perform(on: image)
        return rows(observations.compactMap { observation in
            observation.topCandidates(1).first.map { (text: $0.string, box: observation.boundingBox.cgRect) }
        })
    }

    @concurrent
    static func scan(fromImage url: URL) async throws -> Scan {
        try await scan(pageCount: 1) { _ in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxDimension
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
    }

    @concurrent
    static func scan(fromPDF url: URL) async throws -> Scan {
        guard let document = PDFDocument(url: url), !document.isLocked else {
            throw HealthError.invalid("Das PDF lässt sich nicht öffnen oder ist passwortgeschützt.")
        }
        return try await scan(pageCount: document.pageCount) { index in
            guard let page = document.page(at: index) else { return nil }
            let bounds = page.bounds(for: .mediaBox)
            guard !bounds.isEmpty, bounds.width.isFinite, bounds.height.isFinite else { return nil }
            // Auch ungewöhnlich große Seiten begrenzen. A4 behält die bisherige Auflösung.
            let scale = min(4, CGFloat(maxDimension) / max(bounds.width, bounds.height))
            guard let context = CGContext(data: nil, width: Int(ceil(bounds.width * scale)), height: Int(ceil(bounds.height * scale)),
                                          bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
            context.scaleBy(x: scale, y: scale)
            page.draw(with: .mediaBox, to: context)
            return context.makeImage()
        }
    }

    /// Normierte Rechtecke (Ursprung unten links) nach Höhe gruppieren, innerhalb einer Zeile nach links sortieren.
    static func rows(_ items: [(text: String, box: CGRect)]) -> [String] {
        let sorted = items.sorted { $0.box.midY > $1.box.midY }
        let heights = sorted.map(\.box.height).sorted()
        let tolerance = (heights.isEmpty ? 0.01 : heights[heights.count / 2]) * 0.6
        var rows: [[(text: String, box: CGRect)]] = []
        for item in sorted {
            if let last = rows.last?.first, abs(last.box.midY - item.box.midY) <= tolerance {
                rows[rows.count - 1].append(item)
            } else {
                rows.append([item])
            }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: "   ") }
    }
}
