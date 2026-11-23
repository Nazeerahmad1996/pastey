import AppKit
import XCTest
@testable import Pastey

final class OCRIntegrationTests: XCTestCase {
    func testRecognizesGeneratedClipboardImage() throws {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 900,
            pixelsHigh: 180,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 900, height: 180).fill()
        let phrase = "LOCAL CLIPBOARD 2026"
        (phrase as NSString).draw(at: NSPoint(x: 35, y: 55), withAttributes: [
            .font: NSFont.systemFont(ofSize: 60, weight: .regular),
            .foregroundColor: NSColor.black
        ])
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))

        let recognized = OCRIndexer.recognizeText(in: png)
        let normalized = recognized.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        XCTAssertTrue(normalized.contains(phrase), "Recognized text: \(recognized)")
    }

    func testInvalidImageDataReturnsEmptyText() {
        XCTAssertEqual(OCRIndexer.recognizeText(in: Data("not an image".utf8)), "")
    }
}
