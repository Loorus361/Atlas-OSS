import CoreGraphics
import Foundation
import ImageIO
import PDFKit

/// Liefert PCC ausschließlich die Seitenbilder. Die App erkennt selbst weder Text noch Tabellen.
enum HealthDocumentReader {
    private static let maximumEdge = 2048

    struct Scan: Sendable {
        let images: [CGImage]
    }

    /// Originalseiten nacheinander laden. Alle Anhänge zusammen belegen höchstens etwa 64 MiB.
    /// Bei einer fehlerhaften Seite nie einen Teilbeleg übertragen.
    static func scan(pageCount: Int, isolation: isolated (any Actor)? = #isolation,
                     image: (Int) -> CGImage?) async throws -> Scan {
        guard pageCount > 0 else { throw HealthError.invalid("Der Beleg enthält keine Seiten.") }
        guard pageCount <= 16 else {
            throw HealthError.invalid("Der Beleg hat mehr als 16 Seiten. Bitte von Hand erfassen.")
        }
        let edge = min(maximumEdge, Int(sqrt(16_777_216.0 / Double(pageCount))))
        var images: [CGImage] = []
        for index in 0..<pageCount {
            try Task.checkCancellation()
            guard let page = autoreleasepool(invoking: { image(index) }),
                  let attachment = await scaled(page, edge: edge) else {
                throw HealthError.invalid("Seite \(index + 1) von \(pageCount) konnte nicht gelesen werden. Der Beleg wurde nicht übernommen.")
            }
            images.append(attachment)
        }
        try Task.checkCancellation()
        return Scan(images: images)
    }

    @concurrent
    private static func scaled(_ page: CGImage, edge: Int) async -> CGImage? {
        let scale = min(1, CGFloat(edge) / CGFloat(max(page.width, page.height)))
        let width = Int(ceil(CGFloat(page.width) * scale)), height = Int(ceil(CGFloat(page.height) * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
        context.draw(page, in: bounds)
        return context.makeImage()
    }

    @concurrent
    static func scan(fromImage url: URL) async throws -> Scan {
        try await scan(pageCount: 1) { _ in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maximumEdge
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
            let scale = min(4, CGFloat(maximumEdge) / max(bounds.width, bounds.height))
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
}
