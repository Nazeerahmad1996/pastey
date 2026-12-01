import Foundation
import SwiftUI
import AppKit

public enum ItemType: String, Codable, CaseIterable {
    case text
    case code
    case color
    case link
    case image
    case file

    public var displayName: String {
        switch self {
        case .text: return "Text"
        case .code: return "Code"
        case .color: return "Color"
        case .link: return "Link"
        case .image: return "Image"
        case .file: return "Files"
        }
    }

    public var headerColor: Color {
        switch self {
        case .text: return Color(hex: "#1E293B") ?? .black
        case .code: return Color(hex: "#1E293B") ?? .black
        case .color: return Color(hex: "#312E81") ?? .purple
        case .link: return Color(hex: "#2563EB") ?? .blue
        case .image: return Color(hex: "#EA580C") ?? .orange
        case .file: return Color(hex: "#0284C7") ?? .blue
        }
    }
}

/// The representations belonging to one original NSPasteboardItem. Keeping the
/// item boundary matters when Finder copies several files at once.
public struct PasteboardRecord: Codable, Hashable {
    public var representations: [String: Data]

    public init(representations: [String: Data]) {
        self.representations = representations
    }
}

public enum PasteyPreferences {
    public static let capturePaused = "pastey.capturePaused"
    public static let historyLimit = "pastey.historyLimit"
    public static let retentionDays = "pastey.retentionDays"
    public static let excludedBundleIDs = "pastey.excludedBundleIDs"
}

public struct Pinboard: Identifiable, Codable, Hashable {
    public let id: String
    public var name: String
    public var colorHex: String
    public var isSystem: Bool

    public init(id: String = UUID().uuidString, name: String, colorHex: String, isSystem: Bool = false) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.isSystem = isSystem
    }

    public var color: Color {
        Color(hex: colorHex) ?? .gray
    }
}

public struct PasteyItem: Identifiable, Codable, Hashable {
    public let id: String
    public var title: String?
    public var content: String
    public var rawType: ItemType
    public var checksum: String
    public var timestamp: Date
    public var sourceAppName: String
    public var sourceBundleId: String?
    public var characterCount: Int
    public var pinboardId: String?
    public var pinboardOrder: Double?
    public var colorHex: String?
    public var imageDimensions: String?
    public var imageData: Data?
    public var pasteboardRecords: [PasteboardRecord]?
    public var fileURLs: [String]?

    public init(
        id: String = UUID().uuidString,
        title: String? = nil,
        content: String,
        rawType: ItemType,
        checksum: String,
        timestamp: Date = Date(),
        sourceAppName: String = "Finder",
        sourceBundleId: String? = nil,
        characterCount: Int? = nil,
        pinboardId: String? = nil,
        colorHex: String? = nil,
        imageDimensions: String? = nil,
        imageData: Data? = nil,
        pasteboardRecords: [PasteboardRecord]? = nil,
        fileURLs: [String]? = nil,
        pinboardOrder: Double? = nil
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.rawType = rawType
        self.checksum = checksum
        self.timestamp = timestamp
        self.sourceAppName = sourceAppName
        self.sourceBundleId = sourceBundleId
        self.characterCount = characterCount ?? content.count
        self.pinboardId = pinboardId
        self.pinboardOrder = pinboardOrder
        self.colorHex = colorHex
        self.imageDimensions = imageDimensions
        self.imageData = imageData
        self.pasteboardRecords = pasteboardRecords
        self.fileURLs = fileURLs
    }

    public var relativeTime: String {
        let seconds = Int(-timestamp.timeIntervalSinceNow)
        if seconds < 10 { return "now" }
        if seconds < 60 { return "\(seconds) seconds ago" }
        let minutes = seconds / 60
        if minutes == 1 { return "1 minute ago" }
        if minutes < 60 { return "\(minutes) minutes ago" }
        let hours = minutes / 60
        if hours == 1 { return "1 hour ago" }
        if hours < 24 { return "\(hours) hours ago" }
        let days = hours / 24
        if days == 1 { return "1 day ago" }
        return "\(days) days ago"
    }
}

extension Color {
    public init?(hex: String) {
        var cleanHex = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanHex.hasPrefix("#") {
            cleanHex.remove(at: cleanHex.startIndex)
        }
        if cleanHex.count == 3 {
            cleanHex = cleanHex.map { String(repeating: String($0), count: 2) }.joined()
        }
        if cleanHex.count == 8, let intVal = UInt64(cleanHex, radix: 16) {
            let r = Double((intVal >> 24) & 0xFF) / 255.0
            let g = Double((intVal >> 16) & 0xFF) / 255.0
            let b = Double((intVal >> 8) & 0xFF) / 255.0
            let a = Double(intVal & 0xFF) / 255.0
            self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
            return
        }
        guard cleanHex.count == 6, let intVal = UInt64(cleanHex, radix: 16) else {
            return nil
        }
        let r = Double((intVal >> 16) & 0xFF) / 255.0
        let g = Double((intVal >> 8) & 0xFF) / 255.0
        let b = Double(intVal & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }

    public var hexString: String {
        guard let components = NSColor(self).usingColorSpace(.sRGB) else { return "#FFFFFF" }
        let r = Int(components.redComponent * 255.0)
        let g = Int(components.greenComponent * 255.0)
        let b = Int(components.blueComponent * 255.0)
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
