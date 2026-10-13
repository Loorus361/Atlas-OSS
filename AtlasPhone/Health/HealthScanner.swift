import PDFKit
import SwiftUI
import Vision
import VisionKit

/// Belege einlesen (#82): Kamera (VisionKit) oder PDF/Bild aus Dateien, Texterkennung auf dem Gerät (Vision).
/// Fotos und Dateien werden nicht gespeichert; nur die erkannten Zeilen gehen an `HealthInvoiceParser`.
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

    /// PDF-Seiten werden gerendert und wie Fotos gelesen, damit Tabellenzeilen gleich zusammengesetzt werden.
    static func lines(fromPDF url: URL) async throws -> [String] {
        guard let document = PDFDocument(url: url) else { throw HealthError.invalid("Die Datei lässt sich nicht als PDF öffnen.") }
        var images: [CGImage] = []
        for index in 0..<min(document.pageCount, 6) {
            guard let page = document.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let scale: CGFloat = 2.5
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: bounds.width * scale, height: bounds.height * scale))
            let image = renderer.image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: renderer.format.bounds.size))
                context.cgContext.translateBy(x: 0, y: bounds.height * scale)
                context.cgContext.scaleBy(x: scale, y: -scale)
                page.draw(with: .mediaBox, to: context.cgContext)
            }
            if let cg = image.cgImage { images.append(cg) }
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

/// Kamera für Belege (VisionKit). Auf Geräten ohne Unterstützung (Simulator) nicht anbieten.
struct HealthDocumentCamera: UIViewControllerRepresentable {
    let completion: ([CGImage]) -> Void

    static var isAvailable: Bool { VNDocumentCameraViewController.isSupported }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let completion: ([CGImage]) -> Void
        init(completion: @escaping ([CGImage]) -> Void) { self.completion = completion }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            completion((0..<scan.pageCount).compactMap { scan.imageOfPage(at: $0).cgImage })
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { completion([]) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { completion([]) }
    }
}
