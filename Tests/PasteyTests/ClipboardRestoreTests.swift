import XCTest
import AppKit
@testable import Pastey

final class ClipboardRestoreTests: XCTestCase {
    func testRichTextRoundTripAndPlainTextOverride() throws {
        let board = NSPasteboard(name: .init("PasteyRestore-" + UUID().uuidString))
        defer { board.releaseGlobally() }
        let rtf = Data("{\\rtf1\\ansi \\b Hello}".utf8)
        let item = PasteyItem(content: "Hello", rawType: .text, checksum: "x", pasteboardRecords: [
            PasteboardRecord(representations: [NSPasteboard.PasteboardType.string.rawValue: Data("Hello".utf8), NSPasteboard.PasteboardType.rtf.rawValue: rtf])
        ])
        XCTAssertTrue(QuickPasteManager.shared.write(items: [item], plain: false, pasteboard: board))
        XCTAssertEqual(board.data(forType: .rtf), rtf)
        XCTAssertEqual(board.string(forType: .string), "Hello")
        XCTAssertTrue(QuickPasteManager.shared.write(items: [item], plain: true, pasteboard: board))
        XCTAssertNil(board.data(forType: .rtf))
        XCTAssertEqual(board.string(forType: .string), "Hello")
    }
    func testFilesAndImagesRetainBinaryRepresentations() {
        let board = NSPasteboard(name: .init("PasteyRestore-" + UUID().uuidString))
        defer { board.releaseGlobally() }
        let files = PasteyItem(content: "Files", rawType: .file, checksum: "f", pasteboardRecords: [
            PasteboardRecord(representations: [NSPasteboard.PasteboardType.fileURL.rawValue: Data("file:///tmp/one.txt".utf8)]),
            PasteboardRecord(representations: [NSPasteboard.PasteboardType.fileURL.rawValue: Data("file:///tmp/two.txt".utf8)])
        ])
        XCTAssertTrue(QuickPasteManager.shared.write(items: [files], plain: false, pasteboard: board))
        XCTAssertEqual(board.pasteboardItems?.count, 2)
        XCTAssertEqual(board.pasteboardItems?.last?.string(forType: .fileURL), "file:///tmp/two.txt")
        let data = Data([0x89, 0x50, 0x4e, 0x47, 1, 2, 3])
        let image = PasteyItem(content: "Image", rawType: .image, checksum: "i", pasteboardRecords: [PasteboardRecord(representations: [NSPasteboard.PasteboardType.png.rawValue: data])])
        XCTAssertTrue(QuickPasteManager.shared.write(items: [image], plain: false, pasteboard: board))
        XCTAssertEqual(board.data(forType: .png), data)
        XCTAssertNil(board.string(forType: .string))
        XCTAssertNotNil(board.data(forType: PasteboardMonitor.internalType))
    }
}
