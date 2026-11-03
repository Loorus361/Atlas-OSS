import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Vision

/// Belege einlesen auf Mac und iPhone (#82): Bilder oder PDF, Texterkennung auf dem Gerät (Vision). Fotos und Dateien
/// werden nicht gespeichert; nur die erkannten Zeilen gehen an `HealthInvoiceParser`.
enum HealthTextReader {
    /// Zeilen in Lesereihenfolge; Textstücke auf gleicher Höhe (Tabellenspalten) werden zu einer Zeile verbunden.
    static func lines(from images: [CGImage]) async throws -> [String] {
        var result: [String] = []
        for image in images {
            var request = RecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = [Locale.Language(identifier: "de-DE")]
            request.usesLanguageCorrection = true
            let observations = try await request.perform(on: image)
            result += rows(observations.compactMap { observation in
                observation.topCandidates(1).first.map { (text: $0.string, box: observation.boundingBox.cgRect) }
            })
        }
        return result
    }

    static func lines(fromImage url: URL) async throws -> [String] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw HealthError.invalid("Das Bild lässt sich nicht öffnen.")
        }
        return try await lines(from: [image])
    }

    /// PDF-Seiten werden gerendert und wie Fotos gelesen, damit Tabellenzeilen gleich zusammengesetzt werden.
    static func lines(fromPDF url: URL) async throws -> [String] {
        guard let document = PDFDocument(url: url) else { throw HealthError.invalid("Die Datei lässt sich nicht als PDF öffnen.") }
        var images: [CGImage] = []
        for index in 0..<min(document.pageCount, 6) {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let scale: CGFloat = 2.5
            guard let context = CGContext(data: nil, width: Int(bounds.width * scale), height: Int(bounds.height * scale),
                                          bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
            context.scaleBy(x: scale, y: scale)
            page.draw(with: .mediaBox, to: context)
            if let image = context.makeImage() { images.append(image) }
        }
        return try await lines(from: images)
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
