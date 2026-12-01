import XCTest
import AppKit
@testable import Pastey

final class LocalEngineTests: XCTestCase {
    private var directory: URL!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("PasteyTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: "PasteyTests-" + UUID().uuidString)!
        defaults.setVolatileDomain([:], forName: UserDefaults.argumentDomain)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private var database: URL { directory.appendingPathComponent("history.json") }
    private func store() -> StorageManager { StorageManager(fileURL: database, defaults: defaults) }
    private func item(_ content: String, pinned: String? = nil, date: Date = Date()) -> PasteyItem {
        let record = PasteboardRecord(representations: [NSPasteboard.PasteboardType.string.rawValue: Data(content.utf8)])
        return PasteyItem(content: content, rawType: .text, checksum: PasteboardMonitor.checksum(for: [record]),
                          timestamp: date, pinboardId: pinned, pasteboardRecords: [record])
    }
    private func pasteboard() -> NSPasteboard { NSPasteboard(name: NSPasteboard.Name("PasteyTests-" + UUID().uuidString)) }

    func testFreshInstallHasNoFabricatedHistory() {
        let storage = store()
        XCTAssertTrue(storage.items.isEmpty)
        XCTAssertEqual(storage.pinboards.map(\.id), ["clipboard"])
        XCTAssertNil(storage.storageError)
    }

    func testLegacyHistoryWithoutPayloadOrVersionMigrates() throws {
        let original: [String: Any] = [
            "items": [["id": "legacy", "content": "hello", "rawType": "text", "checksum": "old-hash",
                       "timestamp": 800000000.0, "sourceAppName": "Notes", "characterCount": 5]],
            "pinboards": []
        ]
        try JSONSerialization.data(withJSONObject: original).write(to: database)
        let storage = store()
        XCTAssertEqual(storage.items.map(\.content), ["hello"])
        XCTAssertNil(storage.items.first?.pasteboardRecords)
        XCTAssertEqual(storage.pinboards.map(\.id), ["clipboard"])
        storage.addItem(item("new"))
        XCTAssertEqual(store().items.count, 2)
    }

    func testDuplicateMovesToFrontAndKeepsPinAndTitle() {
        let storage = store()
        storage.addPinboard(name: "Work", colorHex: "#FFFFFF")
        let board = storage.pinboards.last!.id
        let original = item("repeat", pinned: board)
        storage.addItem(original)
        storage.updateTitle(id: original.id, newTitle: "My label")
        storage.addItem(item("other"))
        storage.addItem(item("repeat"))
        XCTAssertEqual(storage.items.count, 2)
        XCTAssertEqual(storage.items.first?.id, original.id)
        XCTAssertEqual(storage.items.first?.pinboardId, board)
        XCTAssertEqual(storage.items.first?.title, "My label")
        XCTAssertEqual(store().items.first?.id, original.id)
    }

    func testRetentionPrunesHistoryAndPreservesPinned() {
        defaults.setVolatileDomain([PasteyPreferences.historyLimit: 2, PasteyPreferences.retentionDays: 7], forName: UserDefaults.argumentDomain)
        let storage = store()
        let old = Date().addingTimeInterval(-30 * 86400)
        storage.addItem(item("pinned", pinned: "board", date: old))
        storage.addItem(item("expired", date: old))
        for value in ["one", "two", "three"] { storage.addItem(item(value)) }
        XCTAssertEqual(Set(storage.items.map(\.content)), Set(["pinned", "two", "three"]))
        storage.clearHistory()
        XCTAssertEqual(storage.items.map(\.content), ["pinned"])
    }

    func testCorruptStoreIsPreservedAndErrorIsVisible() throws {
        let corrupt = Data("{incomplete".utf8)
        try corrupt.write(to: database)
        let storage = store()
        XCTAssertNotNil(storage.storageError)
        storage.addItem(item("session-only"))
        XCTAssertEqual(try Data(contentsOf: database), corrupt)
        XCTAssertNotNil(storage.storageError)
    }

    func testCapturePreservesRichTextAndMultipleFileItems() throws {
        let monitor = PasteboardMonitor(defaults: defaults)
        let board = pasteboard()
        defer { board.releaseGlobally() }
        let rich = NSPasteboardItem()
        rich.setString("styled", forType: .string)
        let rtf = Data("{\\rtf1 styled}".utf8)
        rich.setData(rtf, forType: .rtf)
        board.writeObjects([rich])
        let captured = try XCTUnwrap(monitor.captureItem(from: board, sourceAppName: "Notes", sourceBundleID: "com.apple.Notes"))
        XCTAssertEqual(captured.content, "styled")
        XCTAssertEqual(captured.pasteboardRecords?.first?.representations[NSPasteboard.PasteboardType.rtf.rawValue], rtf)
        board.clearContents()
        let fileA = NSPasteboardItem(), fileB = NSPasteboardItem()
        fileA.setString("file:///tmp/first.txt", forType: .fileURL)
        fileB.setString("file:///tmp/second.txt", forType: .fileURL)
        board.writeObjects([fileA, fileB])
        let files = try XCTUnwrap(monitor.captureItem(from: board, sourceAppName: "Finder", sourceBundleID: "com.apple.finder"))
        XCTAssertEqual(files.rawType, .file)
        XCTAssertEqual(files.fileURLs?.count, 2)
        XCTAssertEqual(files.pasteboardRecords?.count, 2)
    }

    func testConfidentialAndExcludedClipboardItemsAreIgnored() {
        let monitor = PasteboardMonitor(defaults: defaults)
        let board = pasteboard()
        defer { board.releaseGlobally() }
        board.setString("secret", forType: .string)
        board.setString("1", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        XCTAssertNil(monitor.captureItem(from: board, sourceAppName: "Notes", sourceBundleID: "com.apple.Notes"))
        board.clearContents()
        board.setString("secret", forType: .string)
        XCTAssertNil(monitor.captureItem(from: board, sourceAppName: "1Password", sourceBundleID: "com.agilebits.onepassword7"))
        defaults.setVolatileDomain([PasteyPreferences.excludedBundleIDs: "com.apple.Notes\ncom.apple.Terminal"], forName: UserDefaults.argumentDomain)
        XCTAssertNil(monitor.captureItem(from: board, sourceAppName: "Notes", sourceBundleID: "com.apple.Notes"))
    }

    func testPayloadHashDistinguishesFormattingAndItemBoundaries() {
        let a = PasteboardRecord(representations: ["text": Data("same".utf8)])
        let b = PasteboardRecord(representations: ["text": Data("same".utf8), "rtf": Data("rich".utf8)])
        XCTAssertNotEqual(PasteboardMonitor.checksum(for: [a]), PasteboardMonitor.checksum(for: [b]))
        XCTAssertNotEqual(PasteboardMonitor.checksum(for: [a, a]), PasteboardMonitor.checksum(for: [a]))
        XCTAssertEqual(PasteboardMonitor.classifyContent("#abc").0, .text)
        XCTAssertEqual(PasteboardMonitor.classifyContent("#aabbcc").1, "#AABBCC")
    }

    func testPayloadRoundTripKeepsMetadataSmallAndPayloadImmutable() throws {
        let storage = store()
        let image = Data(repeating: 0x42, count: 1024 * 1024)
        let record = PasteboardRecord(representations: [NSPasteboard.PasteboardType.png.rawValue: image])
        let original = PasteyItem(content: "Image", rawType: .image, checksum: PasteboardMonitor.checksum(for: [record]),
                                 imageData: Data([1, 2, 3]), pasteboardRecords: [record])
        storage.addItem(original)
        XCTAssertNil(storage.storageError)
        XCTAssertLessThan(try Data(contentsOf: database).count, 10_000)
        let payloadDirectory = directory.appendingPathComponent("Payloads")
        let payload = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: payloadDirectory,
                                                                           includingPropertiesForKeys: nil).first)
        let oldDate = Date(timeIntervalSince1970: 100)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: payload.path)
        storage.updateTitle(id: original.id, newTitle: "Screenshot")
        let afterDate = try FileManager.default.attributesOfItem(atPath: payload.path)[.modificationDate] as? Date
        XCTAssertEqual(afterDate, oldDate, "A metadata edit must not rewrite the immutable payload")
        let restored = try XCTUnwrap(store().items.first)
        XCTAssertEqual(restored.imageData, original.imageData)
        XCTAssertEqual(restored.pasteboardRecords, original.pasteboardRecords)
        XCTAssertEqual(restored.title, "Screenshot")
    }

    func testFailedPayloadMigrationPreservesLegacyMetadataCommit() throws {
        let record = PasteboardRecord(representations: [NSPasteboard.PasteboardType.string.rawValue: Data("legacy rich".utf8)])
        let original = item("legacy rich")
        let envelope = try JSONSerialization.jsonObject(with: JSONEncoder().encode(original))
        let legacy = try JSONSerialization.data(withJSONObject: ["items": [envelope], "pinboards": []])
        try legacy.write(to: database)
        // A non-directory at the payload directory path makes migration fail.
        try Data("occupied".utf8).write(to: directory.appendingPathComponent("Payloads"))
        let storage = store()
        XCTAssertEqual(storage.items.first?.pasteboardRecords, [record])
        storage.updateTitle(id: original.id, newTitle: "New label")
        XCTAssertNotNil(storage.storageError)
        XCTAssertEqual(try Data(contentsOf: database), legacy)
    }

    func testSearchIncludesOtherPinboards() {
        let storage = store()
        storage.addItem(item("needle", pinned: "elsewhere"))
        storage.activePinboardId = "current"
        XCTAssertTrue(storage.filteredItems.isEmpty)
        storage.searchText = "needle"
        XCTAssertEqual(storage.filteredItems.map(\.content), ["needle"])
    }

    func testDeletedAndPrunedPayloadsAreRemovedAndUndoCanRestore() throws {
        defaults.setVolatileDomain([PasteyPreferences.historyLimit: 1], forName: UserDefaults.argumentDomain)
        let storage = store()
        storage.addPinboard(name: "Saved", colorHex: "#FFFFFF")
        let boardID = storage.pinboards.last!.id
        let pinned = item("pinned", pinned: boardID)
        let temporary = item("temporary")
        let newest = item("newest")
        let payloads = directory.appendingPathComponent("Payloads")
        func count() throws -> Int {
            try FileManager.default.contentsOfDirectory(at: payloads, includingPropertiesForKeys: nil).count
        }
        storage.addItem(pinned)
        storage.addItem(temporary)
        XCTAssertEqual(try count(), 2)
        storage.addItem(newest)
        XCTAssertEqual(try count(), 2, "Retention must remove the expired payload and keep the pinned one")
        XCTAssertEqual(Set(store().items.map(\.content)), Set(["pinned", "newest"]))
        storage.deleteItem(id: newest.id)
        XCTAssertEqual(try count(), 1)
        XCTAssertEqual(store().items.map(\.content), ["pinned"])
        storage.addItem(newest) // Undo uses the in-memory representation.
        XCTAssertEqual(try count(), 2)
        XCTAssertEqual(store().items.first?.pasteboardRecords, newest.pasteboardRecords)
        storage.clearHistory()
        XCTAssertEqual(try count(), 1)
        XCTAssertNil(storage.storageError)
    }

    func testPayloadCleanupLeavesUnrelatedFilesDirectoriesAndSymlinks() throws {
        let storage = store()
        let original = item("delete me")
        storage.addItem(original)
        let payloads = directory.appendingPathComponent("Payloads")
        let unrelated = payloads.appendingPathComponent("notes.txt")
        try Data("keep".utf8).write(to: unrelated)
        let directoryName = String(repeating: "a", count: 64) + ".plist"
        let nested = payloads.appendingPathComponent(directoryName)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: false)
        let target = directory.appendingPathComponent("external-target")
        try Data("keep".utf8).write(to: target)
        let link = payloads.appendingPathComponent(String(repeating: "b", count: 64) + ".plist")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        storage.deleteItem(id: original.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: nested.path))
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), target.path)
        XCTAssertEqual(try Data(contentsOf: target), Data("keep".utf8))
        XCTAssertNil(storage.storageError)
    }

    func testPinboardOrderPersistsWithoutChangingClipboardChronology() {
        let storage = store()
        storage.addPinboard(name: "Work", colorHex: "#FFFFFF")
        storage.addPinboard(name: "Other", colorHex: "#FFFFFF")
        let boardID = storage.pinboards[1].id
        let otherID = storage.pinboards[2].id
        let a = item("a"), b = item("b"), c = item("c"), outside = item("outside")
        for entry in [a, b, c, outside] { storage.addItem(entry) }
        for entry in [a, b, c] { storage.pinItem(id: entry.id, toPinboardId: boardID) }
        storage.pinItem(id: outside.id, toPinboardId: otherID)
        XCTAssertEqual(storage.orderedItems(inPinboardID: boardID).map(\.content), ["a", "b", "c"])
        let historyOrder = storage.items.map(\.id)
        storage.reorderPinnedItem(id: c.id, beforeID: a.id, pinboardID: boardID)
        storage.reorderPinnedItem(id: outside.id, beforeID: a.id, pinboardID: boardID) // Invalid cross-board move.
        XCTAssertEqual(storage.orderedItems(inPinboardID: boardID).map(\.content), ["c", "a", "b"])
        XCTAssertEqual(storage.items.map(\.id), historyOrder)
        let restored = store()
        restored.activePinboardId = boardID
        XCTAssertEqual(restored.filteredItems.map(\.content), ["c", "a", "b"])
        XCTAssertEqual(restored.filteredItems.compactMap(\.pinboardOrder), [0, 1, 2])
        restored.reorderPinnedItem(id: c.id, beforeID: nil, pinboardID: boardID)
        XCTAssertEqual(restored.orderedItems(inPinboardID: boardID).map(\.content), ["a", "b", "c"])
    }

    func testHexColorClassificationHandlesHashlessAndAlpha() {
        let withHash = PasteboardMonitor.classifyContent("#ff5733")
        XCTAssertEqual(withHash.0, .color)
        XCTAssertEqual(withHash.1, "#FF5733")

        let withoutHash = PasteboardMonitor.classifyContent("215b58")
        XCTAssertEqual(withoutHash.0, .color)
        XCTAssertEqual(withoutHash.1, "#215B58")

        let withAlpha = PasteboardMonitor.classifyContent("#33885ecc")
        XCTAssertEqual(withAlpha.0, .color)
        XCTAssertEqual(withAlpha.1, "#33885ECC")

        // Plain 6-digit numbers without A-F stay text.
        let numeric = PasteboardMonitor.classifyContent("123456")
        XCTAssertEqual(numeric.0, .text)
        XCTAssertNil(numeric.1)
    }

    func testDateFilterMatchesCalendarRanges() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 15))!
        let today = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 9))!
        let yesterday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 18))!
        let lastWeek = calendar.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 12))!
        let old = calendar.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: 12))!

        XCTAssertTrue(DateFilter.today.matches(today, now: now, calendar: calendar))
        XCTAssertFalse(DateFilter.today.matches(yesterday, now: now, calendar: calendar))
        XCTAssertTrue(DateFilter.yesterday.matches(yesterday, now: now, calendar: calendar))
        XCTAssertFalse(DateFilter.yesterday.matches(today, now: now, calendar: calendar))
        XCTAssertTrue(DateFilter.lastWeek.matches(lastWeek, now: now, calendar: calendar))
        XCTAssertTrue(DateFilter.last30Days.matches(lastWeek, now: now, calendar: calendar))
        XCTAssertFalse(DateFilter.last30Days.matches(old, now: now, calendar: calendar))
    }
}
