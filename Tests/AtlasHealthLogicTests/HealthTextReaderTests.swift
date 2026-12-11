import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import AtlasHealthLogic

struct HealthTextReaderTests {
    private func draw(_ text: String, in context: CGContext) {
        let font = CTFontCreateWithName("Helvetica" as CFString, 28, nil)
        let line = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        context.textPosition = CGPoint(x: 24, y: 70)
        CTLineDraw(CTLineCreateWithAttributedString(line), context)
    }

    @Test func readsSeventhPDFPageInOrder() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var bounds = CGRect(x: 0, y: 0, width: 400, height: 160)
        let document = try #require(CGContext(url as CFURL, mediaBox: &bounds, nil))
        for page in 1...7 {
            document.beginPDFPage(nil)
            draw(page == 7 ? "Schlussbetrag 789" : "Rechnung Seite \(page)", in: document)
            document.endPDFPage()
        }
        document.closePDF()
        let lines = try await HealthTextReader.lines(fromPDF: url)
        #expect(lines.first?.contains("Rechnung") == true)
        #expect(lines.last?.contains("789") == true)
    }

    private func scanPage(_ index: Int) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 400, height: 160, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 160))
        context.setFillColor(gray: 0, alpha: 1)
        draw("Rechnung Seite \(index + 1)", in: context)
        return try #require(context.makeImage())
    }

    @Test func scanKeepsOrderAndRejectsAnIncompleteDocument() async throws {
        let pages = try (0..<3).map(scanPage)
        let lines = try await HealthTextReader.lines(pageCount: pages.count) { pages[$0] }
        #expect(lines.count == 3)
        #expect(lines.first?.contains("1") == true && lines.last?.contains("3") == true)
        do {
            _ = try await HealthTextReader.lines(pageCount: 3) { $0 == 1 ? nil : pages[$0] }
            Issue.record("Fehlende zweite Seite übergangen")
        } catch {
            #expect(error.localizedDescription.contains("Seite 2 von 3"))
        }
    }
}
