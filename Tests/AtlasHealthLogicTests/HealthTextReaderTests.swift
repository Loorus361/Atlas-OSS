import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Testing
@testable import AtlasHealthLogic

struct HealthTextReaderTests {
    private func draw(_ text: String, in context: CGContext) {
        let font = CTFontCreateWithName("Helvetica" as CFString, 28, nil)
        let line = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        context.textPosition = CGPoint(x: 24, y: 70)
        CTLineDraw(CTLineCreateWithAttributedString(line), context)
    }

    @Test(arguments: [false, true])
    func readsSeventhPDFPageInOrder(blankSecondPage: Bool) async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var bounds = CGRect(x: 0, y: 0, width: 400, height: 160)
        let document = try #require(CGContext(url as CFURL, mediaBox: &bounds, nil))
        for page in 1...7 {
            document.beginPDFPage(nil)
            if !blankSecondPage || page != 2 {
                draw(page == 7 ? "Schlussbetrag 789" : "Rechnung Seite \(page)", in: document)
            }
            document.endPDFPage()
        }
        document.closePDF()
        let result = try await HealthTextReader.scan(fromPDF: url)
        #expect(result.pagesWithoutText == (blankSecondPage ? [2] : []))
        let lines = result.lines
        #expect(lines.first?.contains("Rechnung") == true)
        #expect(lines.last?.contains("789") == true)
    }

    @Test func readsRotatedPhotoFromFile() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        let context = try #require(CGContext(data: nil, width: 500, height: 5000, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 500, height: 5000))
        context.translateBy(x: 500, y: 0)
        context.rotate(by: .pi / 2)
        context.scaleBy(x: 3, y: 3)
        context.setFillColor(gray: 0, alpha: 1)
        draw("Rechnung 789", in: context)
        let image = try #require(context.makeImage())
        let file = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(file, image, [kCGImagePropertyOrientation: CGImagePropertyOrientation.right.rawValue] as CFDictionary)
        try #require(CGImageDestinationFinalize(file))
        let result = try await HealthTextReader.scan(fromImage: url)
        #expect(result.lines.joined().contains("789"))
    }

    private func scanPage(_ index: Int?) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 400, height: 160, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 160))
        context.setFillColor(gray: 0, alpha: 1)
        if let index { draw("Rechnung Seite \(index + 1)", in: context) }
        return try #require(context.makeImage())
    }

    @Test func emptyScanDoesNotPrefillAnInvoice() async throws {
        let blank = try scanPage(nil)
        await #expect(throws: HealthError.self) {
            _ = try await HealthTextReader.scan(pageCount: 1) { _ in blank }
        }
    }

    @Test func scanKeepsOrderAndRejectsAnIncompleteDocument() async throws {
        let pages = try (0..<3).map { try scanPage($0) }
        let result = try await HealthTextReader.scan(pageCount: pages.count) { pages[$0] }
        #expect(result.pagesWithoutText.isEmpty)
        let lines = result.lines
        #expect(lines.count == 3)
        #expect(lines.first?.contains("1") == true && lines.last?.contains("3") == true)
        do {
            _ = try await HealthTextReader.scan(pageCount: 3) { $0 == 1 ? nil : pages[$0] }
            Issue.record("Fehlende zweite Seite übergangen")
        } catch {
            #expect(error.localizedDescription.contains("Seite 2 von 3"))
        }
    }
}
