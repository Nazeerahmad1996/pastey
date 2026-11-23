import Foundation
import Combine
import SwiftUI
import CryptoKit

public class StorageManager: ObservableObject {
    public static let shared = StorageManager()

    @Published public var items: [PasteyItem] = []
    @Published public var pinboards: [Pinboard] = []
    @Published public var activePinboardId: String = "clipboard"
    @Published public var searchText: String = ""
    @Published public var selectedTypeFilter: ItemType? = nil
    @Published public private(set) var storageError: String?

    public let fileURL: URL
    private let defaults: UserDefaults
    private var persistenceBlocked = false
    /// Payload identity is immutable for a given content checksum. This cache
    /// keeps ordinary saves from re-encoding or rewriting every old image.
    private var cachedPayloadFiles: [String: String] = [:]
    private var payloadDirectory: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("Payloads", isDirectory: true)
    }

    public init(fileURL: URL? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.fileURL = fileURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pastey", isDirectory: true).appendingPathComponent("pastey_data.json")
        load()
        applyRetention()
    }

    public var filteredItems: [PasteyItem] {
        let tokens = searchText.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let result = items.filter { item in
            guard !tokens.isEmpty || activePinboardId == "clipboard" || item.pinboardId == activePinboardId else { return false }
            guard selectedTypeFilter == nil || item.rawType == selectedTypeFilter else { return false }
            let searchable = [item.content, item.title ?? "", item.sourceAppName, item.rawType.displayName,
                              item.colorHex ?? "", item.fileURLs?.joined(separator: " ") ?? ""].joined(separator: " ")
            return tokens.allSatisfy { searchable.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
        return tokens.isEmpty && activePinboardId != "clipboard" ? result.sorted(by: Self.pinboardPrecedes) : result
    }

    public func orderedItems(inPinboardID id: String) -> [PasteyItem] {
        items.filter { $0.pinboardId == id }.sorted(by: Self.pinboardPrecedes)
    }

    private static func pinboardPrecedes(_ left: PasteyItem, _ right: PasteyItem) -> Bool {
        let a = left.pinboardOrder.flatMap { $0.isFinite ? $0 : nil }
        let b = right.pinboardOrder.flatMap { $0.isFinite ? $0 : nil }
        if let a = a, let b = b, a != b { return a < b }
        if a != nil && b == nil { return true }
        if a == nil && b != nil { return false }
        if left.timestamp != right.timestamp { return left.timestamp > right.timestamp }
        return left.id < right.id
    }

    private func assignContiguousOrders(_ ordered: [PasteyItem]) {
        var positions: [String: Double] = [:]
        for (offset, item) in ordered.enumerated() { positions[item.id] = Double(offset) }
        for index in items.indices {
            if let position = positions[items[index].id] { items[index].pinboardOrder = position }
        }
    }

    public func addItem(_ item: PasteyItem) {
        if let existing = items.firstIndex(where: { $0.checksum == item.checksum }) {
            var moved = items.remove(at: existing)
            // Keep user labels and organization when the same content is copied again.
            moved.timestamp = item.timestamp
            moved.sourceAppName = item.sourceAppName
            moved.sourceBundleId = item.sourceBundleId
            moved.pasteboardRecords = item.pasteboardRecords ?? moved.pasteboardRecords
            moved.imageData = item.imageData ?? moved.imageData
            items.insert(moved, at: 0)
        } else {
            var newItem = item
            if let board = item.pinboardId, item.pinboardOrder == nil {
                let existing = orderedItems(inPinboardID: board)
                assignContiguousOrders(existing)
                newItem.pinboardOrder = Double(existing.count)
            }
            items.insert(newItem, at: 0)
        }
        pruneOldHistory()
        save()
    }

    public func pinItem(id: String, toPinboardId: String?) {
        guard toPinboardId == nil || pinboards.contains(where: { $0.id == toPinboardId && !$0.isSystem }),
              let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard items[index].pinboardId != toPinboardId else { return }
        if let board = toPinboardId {
            let existing = orderedItems(inPinboardID: board)
            assignContiguousOrders(existing)
            items[index].pinboardOrder = Double(existing.count)
        } else {
            items[index].pinboardOrder = nil
        }
        items[index].pinboardId = toPinboardId
        save()
    }

    /// Move a pinned item before another item, or append when beforeID is nil.
    /// This changes only the board's order; clipboard chronology stays intact.
    public func reorderPinnedItem(id: String, beforeID: String?, pinboardID: String) {
        guard pinboards.contains(where: { $0.id == pinboardID && !$0.isSystem }),
              items.contains(where: { $0.id == id && $0.pinboardId == pinboardID }), id != beforeID else { return }
        if let beforeID = beforeID {
            guard items.contains(where: { $0.id == beforeID && $0.pinboardId == pinboardID }) else { return }
        }
        var ordered = orderedItems(inPinboardID: pinboardID)
        guard let index = ordered.firstIndex(where: { $0.id == id }) else { return }
        let moved = ordered.remove(at: index)
        let destination = beforeID.flatMap { target in ordered.firstIndex(where: { $0.id == target }) } ?? ordered.count
        ordered.insert(moved, at: destination)
        assignContiguousOrders(ordered)
        save()
    }

    public func updateTitle(id: String, newTitle: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        items[index].title = title.isEmpty ? nil : title
        save()
    }

    public func updateContent(id: String, content: String) {
        guard let index = items.firstIndex(where: { $0.id == id }),
              items[index].rawType != .image && items[index].rawType != .file else { return }
        let record = PasteboardRecord(representations: ["public.utf8-plain-text": Data(content.utf8)])
        let classification = PasteboardMonitor.classifyContent(content.trimmingCharacters(in: .whitespacesAndNewlines))
        items[index].content = content
        items[index].characterCount = content.count
        items[index].rawType = classification.0
        items[index].colorHex = classification.1
        // An edit intentionally replaces the old rich text with the edited plain text.
        items[index].pasteboardRecords = [record]
        items[index].checksum = PasteboardMonitor.checksum(for: [record])
        save()
    }

    public func deleteItem(id: String) {
        items.removeAll { $0.id == id }
        save()
    }

    public func clearHistory() {
        items.removeAll { $0.pinboardId == nil }
        save()
    }

    public func addPinboard(name: String, colorHex: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        pinboards.append(Pinboard(name: trimmed, colorHex: colorHex))
        save()
    }

    public func renamePinboard(id: String, name: String, colorHex: String? = nil) {
        guard let index = pinboards.firstIndex(where: { $0.id == id && !$0.isSystem }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        pinboards[index].name = trimmed
        if let colorHex = colorHex { pinboards[index].colorHex = colorHex }
        save()
    }

    public func movePinboard(id: String, offset: Int) {
        guard let index = pinboards.firstIndex(where: { $0.id == id && !$0.isSystem }) else { return }
        let target = min(max(1, index + offset), pinboards.count - 1)
        guard target != index else { return }
        let board = pinboards.remove(at: index)
        pinboards.insert(board, at: target)
        save()
    }

    public func deletePinboard(id: String) {
        guard pinboards.contains(where: { $0.id == id && !$0.isSystem }) else { return }
        for index in items.indices where items[index].pinboardId == id {
            items[index].pinboardId = nil
            items[index].pinboardOrder = nil
        }
        pinboards.removeAll { $0.id == id }
        if activePinboardId == id { activePinboardId = "clipboard" }
        save()
    }

    public func applyRetention() {
        let previousCount = items.count
        pruneOldHistory()
        if items.count != previousCount { save() }
    }

    private func pruneOldHistory() {
        let capacity = max(0, defaults.integer(forKey: PasteyPreferences.historyLimit))
        let days = max(0, defaults.integer(forKey: PasteyPreferences.retentionDays))
        let cutoff = days > 0 ? Calendar.current.date(byAdding: .day, value: -days, to: Date()) : nil
        var unpinnedCount = 0
        items.removeAll { item in
            guard item.pinboardId == nil else { return false }
            if let cutoff = cutoff, item.timestamp < cutoff { return true }
            unpinnedCount += 1
            return capacity > 0 && unpinnedCount > capacity
        }
    }

    private struct StorageEnvelope: Codable {
        var schemaVersion: Int?
        let items: [PasteyItem]
        let pinboards: [Pinboard]
        var payloadFiles: [String: String]?
    }

    private struct ItemPayload: Codable, Equatable {
        let imageData: Data?
        let pasteboardRecords: [PasteboardRecord]?
    }

    private enum PersistenceError: LocalizedError {
        case invalidPayloadReference
        case newerSchema(Int)
        var errorDescription: String? {
            switch self {
            case .invalidPayloadReference: return "A clipboard payload reference is invalid."
            case .newerSchema(let version): return "This history uses storage version \(version), which this app cannot open."
            }
        }
    }

    private func validPayloadURL(_ name: String) throws -> URL {
        guard name.range(of: "^[a-f0-9]{64}\\.plist$", options: .regularExpression) != nil else {
            throw PersistenceError.invalidPayloadReference
        }
        return payloadDirectory.appendingPathComponent(name)
    }

    private func load() {
        pinboards = [Pinboard(id: "clipboard", name: "Clipboard", colorHex: "#3B82F6", isSystem: true)]
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: fileURL)
            let envelope = try JSONDecoder().decode(StorageEnvelope.self, from: data)
            if let version = envelope.schemaVersion, version > 3 { throw PersistenceError.newerSchema(version) }
            items = envelope.items.sorted { $0.timestamp > $1.timestamp }
            pinboards += envelope.pinboards.filter { $0.id != "clipboard" }.map { board in
                var board = board
                board.isSystem = false
                return board
            }
            var payloadFailures = 0
            for index in items.indices {
                guard let name = envelope.payloadFiles?[items[index].id] else { continue }
                do {
                    let url = try validPayloadURL(name)
                    let payload = try PropertyListDecoder().decode(ItemPayload.self, from: Data(contentsOf: url))
                    items[index].imageData = payload.imageData
                    items[index].pasteboardRecords = payload.pasteboardRecords
                    cachedPayloadFiles[items[index].checksum] = name
                } catch {
                    payloadFailures += 1
                }
            }
            if payloadFailures > 0 {
                persistenceBlocked = true
                storageError = "\(payloadFailures) clipboard payload(s) could not be opened. History metadata is available, and the original files have been preserved at \(fileURL.deletingLastPathComponent().path)."
            }
        } catch {
            // Do not turn a read/decoding failure into a fresh empty database.
            persistenceBlocked = true
            storageError = "History could not be opened: \(error.localizedDescription). The original file has been preserved at \(fileURL.path)."
        }
    }

    private func save() {
        guard !persistenceBlocked else { return }
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                   attributes: [.posixPermissions: 0o700])
            var nextPayloadFiles = cachedPayloadFiles
            var references: [String: String] = [:]
            var metadata: [PasteyItem] = []
            metadata.reserveCapacity(items.count)
            for item in items {
                if item.imageData != nil || item.pasteboardRecords != nil {
                    let name: String
                    if let cached = nextPayloadFiles[item.checksum],
                       FileManager.default.fileExists(atPath: try validPayloadURL(cached).path) {
                        name = cached
                    } else {
                        name = try writePayload(for: item)
                        nextPayloadFiles[item.checksum] = name
                    }
                    references[item.id] = name
                }
                var row = item
                row.imageData = nil
                row.pasteboardRecords = nil
                metadata.append(row)
            }
            // Publish metadata only after every referenced payload is safely
            // written. Legacy inline data therefore remains valid on failure.
            let data = try JSONEncoder().encode(StorageEnvelope(schemaVersion: 3, items: metadata,
                                                                 pinboards: pinboards, payloadFiles: references))
            try data.write(to: fileURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            let activeNames = Set(references.values)
            let activeChecksums = Set(items.filter { references[$0.id] != nil }.map(\.checksum))
            cachedPayloadFiles = nextPayloadFiles.filter { activeChecksums.contains($0.key) && activeNames.contains($0.value) }
            let cleanupFailures = cleanupOrphanPayloads(preserving: activeNames)
            storageError = cleanupFailures.isEmpty ? nil : "History was saved, but \(cleanupFailures.count) old clipboard payload(s) could not be removed: \(cleanupFailures[0])"
        } catch {
            storageError = "History could not be saved: \(error.localizedDescription). Changes are still available in this session."
        }
    }

    /// Run only after the atomic metadata commit. Names and file kinds are
    /// deliberately narrow so unrelated files or symbolic links are untouched.
    private func cleanupOrphanPayloads(preserving activeNames: Set<String>) -> [String] {
        guard FileManager.default.fileExists(atPath: payloadDirectory.path) else { return [] }
        var failures: [String] = []
        do {
            let directoryKind = try payloadDirectory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard directoryKind.isDirectory == true, directoryKind.isSymbolicLink != true else {
                return ["The payload directory is not a regular directory; cleanup was skipped."]
            }
            let candidates = try FileManager.default.contentsOfDirectory(at: payloadDirectory,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
            for candidate in candidates {
                let name = candidate.lastPathComponent
                guard !activeNames.contains(name),
                      name.range(of: "^[a-f0-9]{64}\\.plist$", options: .regularExpression) != nil else { continue }
                do {
                    let kind = try candidate.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                    guard kind.isRegularFile == true, kind.isSymbolicLink != true else { continue }
                    try FileManager.default.removeItem(at: candidate)
                } catch {
                    failures.append("\(name): \(error.localizedDescription)")
                }
            }
        } catch {
            failures.append(error.localizedDescription)
        }
        return failures
    }

    private func writePayload(for item: PasteyItem) throws -> String {
        try FileManager.default.createDirectory(at: payloadDirectory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        let payload = ItemPayload(imageData: item.imageData, pasteboardRecords: item.pasteboardRecords)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let bytes = try encoder.encode(payload)
        func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
        var name = digest(Data(item.checksum.utf8)) + ".plist"
        var destination = try validPayloadURL(name)
        if FileManager.default.fileExists(atPath: destination.path) {
            if let existing = try? PropertyListDecoder().decode(ItemPayload.self, from: Data(contentsOf: destination)), existing == payload {
                return name
            }
            // A legacy/corrupt file must never be overwritten while an older
            // metadata commit may still reference it.
            name = digest(bytes) + ".plist"
            destination = try validPayloadURL(name)
            if FileManager.default.fileExists(atPath: destination.path),
               let existing = try? Data(contentsOf: destination), existing == bytes { return name }
            if FileManager.default.fileExists(atPath: destination.path) {
                name = digest(bytes + Data(UUID().uuidString.utf8)) + ".plist"
                destination = try validPayloadURL(name)
            }
        }
        try bytes.write(to: destination, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        return name
    }
}
