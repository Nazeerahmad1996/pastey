import AppKit
import SwiftUI

/// In-memory caches for app icons, extracted brand colors, decoded thumbnails,
/// file icons, and syntax-highlighted code snippets so shelf scrolling stays 120fps.
final class VisualCache {
    static let shared = VisualCache()

    private let appIconCache = NSCache<NSString, NSImage>()
    private let fileIconCache = NSCache<NSString, NSImage>()
    private let thumbnailCache = NSCache<NSString, NSImage>()
    private var brandColorCache: [String: Color] = [:]
    private var codeHighlightCache: [String: AttributedString] = [:]
    private let lock = NSLock()

    private init() {
        appIconCache.countLimit = 128
        fileIconCache.countLimit = 128
        thumbnailCache.countLimit = 200
    }

    func appIcon(forBundleID bundleID: String?) -> NSImage? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        let key = bundleID as NSString
        if let cached = appIconCache.object(forKey: key) { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 64, height: 64)
        appIconCache.setObject(icon, forKey: key)
        return icon
    }

    func fileIcon(forPath path: String) -> NSImage {
        let key = path as NSString
        if let cached = fileIconCache.object(forKey: key) { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        fileIconCache.setObject(icon, forKey: key)
        return icon
    }

    func thumbnail(forChecksum checksum: String, data: Data) -> NSImage? {
        let key = checksum as NSString
        if let cached = thumbnailCache.object(forKey: key) { return cached }
        guard let image = NSImage(data: data) else { return nil }
        thumbnailCache.setObject(image, forKey: key)
        return image
    }

    func brandColor(forBundleID bundleID: String?, fallbackType: ItemType) -> Color {
        if let bundleID = bundleID?.lowercased(), !bundleID.isEmpty {
            lock.lock()
            if let cached = brandColorCache[bundleID] {
                lock.unlock()
                return cached
            }
            lock.unlock()

            let resolved = curatedBrandColor(for: bundleID)
                ?? extractDominantColor(from: appIcon(forBundleID: bundleID))
                ?? defaultTypeColor(fallbackType)

            lock.lock()
            brandColorCache[bundleID] = resolved
            lock.unlock()
            return resolved
        }
        return defaultTypeColor(fallbackType)
    }

    private func defaultTypeColor(_ type: ItemType) -> Color {
        switch type {
        case .link: return Color(red: 0.05, green: 0.50, blue: 0.98)
        case .image: return Color(red: 0.98, green: 0.24, blue: 0.34)
        case .file: return Color(red: 0.14, green: 0.58, blue: 0.95)
        case .color: return Color(red: 0.35, green: 0.34, blue: 0.84)
        case .code: return Color(red: 0.96, green: 0.52, blue: 0.12)
        case .text: return Color(red: 0.08, green: 0.49, blue: 0.96)
        }
    }

    private func curatedBrandColor(for bundleID: String) -> Color? {
        let map: [(String, Color)] = [
            ("com.apple.mobilesms", Color(red: 0.18, green: 0.78, blue: 0.34)),
            ("com.apple.maps", Color(red: 0.18, green: 0.76, blue: 0.36)),
            ("com.apple.facetime", Color(red: 0.16, green: 0.78, blue: 0.34)),
            ("whatsapp", Color(red: 0.15, green: 0.76, blue: 0.35)),
            ("spotify", Color(red: 0.11, green: 0.72, blue: 0.33)),
            ("com.apple.safari", Color(red: 0.05, green: 0.52, blue: 0.98)),
            ("com.apple.mail", Color(red: 0.05, green: 0.52, blue: 0.98)),
            ("com.apple.finder", Color(red: 0.13, green: 0.58, blue: 0.96)),
            ("com.apple.dt.xcode", Color(red: 0.08, green: 0.50, blue: 0.95)),
            ("com.microsoft.vscode", Color(red: 0.00, green: 0.48, blue: 0.82)),
            ("com.google.chrome", Color(red: 0.15, green: 0.50, blue: 0.95)),
            ("com.apple.notes", Color(red: 0.95, green: 0.74, blue: 0.08)),
            ("com.apple.photos", Color(red: 0.98, green: 0.25, blue: 0.34)),
            ("com.apple.music", Color(red: 0.98, green: 0.16, blue: 0.33)),
            ("com.apple.ibooksx", Color(red: 0.98, green: 0.54, blue: 0.10)),
            ("com.tinyspeck.slackmacgap", Color(red: 0.36, green: 0.11, blue: 0.40)),
            ("com.adobe.premierepro", Color(red: 0.11, green: 0.06, blue: 0.44)),
            ("com.adobe.photoshop", Color(red: 0.00, green: 0.24, blue: 0.46)),
            ("com.figma.desktop", Color(red: 0.56, green: 0.28, blue: 0.95)),
            ("com.apple.terminal", Color(red: 0.18, green: 0.20, blue: 0.24)),
            ("com.googlecode.iterm2", Color(red: 0.18, green: 0.20, blue: 0.24)),
            ("dev.warp.warp-stable", Color(red: 0.15, green: 0.45, blue: 0.90)),
            ("com.anthropic.claudefordesktop", Color(red: 0.84, green: 0.45, blue: 0.27)),
            ("com.openai.chat", Color(red: 0.15, green: 0.16, blue: 0.18)),
            ("com.google.antigravity", Color(red: 0.17, green: 0.44, blue: 0.95)),
            ("md.obsidian", Color(red: 0.44, green: 0.26, blue: 0.82)),
            ("notion", Color(red: 0.20, green: 0.20, blue: 0.22)),
            ("linear", Color(red: 0.35, green: 0.39, blue: 0.88))
        ]
        for (needle, color) in map where bundleID.contains(needle) {
            return color
        }
        return nil
    }

    private func extractDominantColor(from icon: NSImage?) -> Color? {
        guard let icon else { return nil }
        let sampleSize = 24
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: sampleSize,
            pixelsHigh: sampleSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        icon.draw(in: NSRect(x: 0, y: 0, width: sampleSize, height: sampleSize))
        NSGraphicsContext.restoreGraphicsState()

        // Bucket by 12 hue bins and pick the most vivid dominant color.
        var binWeight = Array(repeating: 0.0, count: 12)
        var binR = Array(repeating: 0.0, count: 12)
        var binG = Array(repeating: 0.0, count: 12)
        var binB = Array(repeating: 0.0, count: 12)

        for y in 2..<(sampleSize - 2) {
            for x in 2..<(sampleSize - 2) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                guard c.alphaComponent > 0.6 else { continue }
                let sat = c.saturationComponent
                let bri = c.brightnessComponent
                // Skip near-white, near-black, and neutral grays.
                guard sat > 0.22, bri > 0.18, bri < 0.96 else { continue }
                let weight = Double(sat * sat) * Double(c.alphaComponent)
                let bin = min(11, Int(c.hueComponent * 12.0))
                binWeight[bin] += weight
                binR[bin] += Double(c.redComponent) * weight
                binG[bin] += Double(c.greenComponent) * weight
                binB[bin] += Double(c.blueComponent) * weight
            }
        }

        guard let bestBin = binWeight.indices.max(by: { binWeight[$0] < binWeight[$1] }),
              binWeight[bestBin] > 1.2 else {
            return nil
        }

        let r = binR[bestBin] / binWeight[bestBin]
        let g = binG[bestBin] / binWeight[bestBin]
        let b = binB[bestBin] / binWeight[bestBin]

        // Ensure white header text remains crisp and legible.
        let nsColor = NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        nsColor.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        let clampedV = min(max(v, 0.32), 0.86)
        let boostedS = min(max(s, 0.55), 0.92)
        return Color(nsColor: NSColor(hue: h, saturation: boostedS, brightness: clampedV, alpha: 1.0))
    }

    static func isLightColor(hex: String) -> Bool {
        var clean = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasPrefix("#") { clean.removeFirst() }
        if clean.count == 3 { clean = clean.map { String(repeating: String($0), count: 2) }.joined() }
        if clean.count == 8 { clean = String(clean.prefix(6)) }
        guard clean.count == 6, let val = UInt64(clean, radix: 16) else { return false }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return luminance > 0.62
    }

    static func displayURL(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://www.", "http://www.", "https://", "http://"] {
            if trimmed.lowercased().hasPrefix(prefix) {
                trimmed = String(trimmed.dropFirst(prefix.count))
                break
            }
        }
        if trimmed.hasSuffix("/") { trimmed.removeLast() }
        return trimmed
    }

    func highlightedCode(_ text: String, checksum: String, isDark: Bool) -> AttributedString {
        let key = "\(checksum)-\(isDark ? "d" : "l")"
        lock.lock()
        if let cached = codeHighlightCache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let snippet = String(text.prefix(1600))
        var result = AttributedString(snippet)
        let nsText = snippet as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        let keywordColor: Color = isDark ? Color(red: 0.99, green: 0.42, blue: 0.66) : Color(red: 0.68, green: 0.14, blue: 0.56)
        let typeColor: Color = isDark ? Color(red: 0.55, green: 0.82, blue: 0.98) : Color(red: 0.11, green: 0.45, blue: 0.68)
        let stringColor: Color = isDark ? Color(red: 0.99, green: 0.52, blue: 0.44) : Color(red: 0.77, green: 0.16, blue: 0.12)
        let numberColor: Color = isDark ? Color(red: 0.82, green: 0.75, blue: 0.41) : Color(red: 0.12, green: 0.35, blue: 0.78)
        let commentColor: Color = isDark ? Color.white.opacity(0.42) : Color.black.opacity(0.42)

        let rules: [(String, Color)] = [
            ("\\b(func|var|let|struct|class|enum|protocol|extension|import|return|if|else|guard|for|while|switch|case|default|private|public|internal|static|final|async|await|try|catch|throw|throws|true|false|nil|null|undefined|const|function|export|from|def|SELECT|FROM|WHERE|ORDER|BY|LIMIT|INSERT|UPDATE|DELETE|JOIN|AND|OR|AS|DESC|ASC)\\b", keywordColor),
            ("\\b[A-Z][A-Za-z0-9_]{1,}\\b", typeColor),
            ("\\b[0-9]+(\\.[0-9]+)?\\b", numberColor),
            ("(\"[^\"\\n]*\"|'[^'\\n]*')", stringColor),
            ("(//[^\\n]*|#[^\\n]*|/\\*[\\s\\S]*?\\*/)", commentColor)
        ]

        for (pattern, color) in rules {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: snippet, range: fullRange) {
                guard let swiftRange = Range(match.range, in: snippet),
                      let attrRange = Range(swiftRange, in: result) else { continue }
                result[attrRange].foregroundColor = color
            }
        }

        lock.lock()
        if codeHighlightCache.count > 160 { codeHighlightCache.removeAll() }
        codeHighlightCache[key] = result
        lock.unlock()
        return result
    }
}
