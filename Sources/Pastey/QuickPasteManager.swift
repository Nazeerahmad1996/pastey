import AppKit
import Combine

public final class QuickPasteManager: ObservableObject {
    public static let shared = QuickPasteManager()
    @Published public var notice: String?
    private var pasteOperation = UUID()

    public func paste(item: PasteyItem, asPlainText: Bool = false) {
        paste(items: [item], asPlainText: asPlainText)
    }

    public func paste(items: [PasteyItem], asPlainText: Bool = false) {
        guard !items.isEmpty, write(items: items, plain: asPlainText || UserDefaults.standard.bool(forKey: "pastey.plainText")) else { return }
        let operation = pasteOperation
        let clipboardGeneration = NSPasteboard.general.changeCount
        let target = PasteyWindowController.shared.previousApplication
        PasteyWindowController.shared.hide()
        target?.activate(options: [])
        guard !UserDefaults.standard.bool(forKey: "pastey.copyOnly") else { return }
        guard AXIsProcessTrusted() else {
            notice = "Copied to the clipboard. Press ⌘V to paste. Enable Accessibility in Settings for direct paste."
            return
        }
        guard let target, !target.isTerminated, target.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            notice = "Copied to the clipboard. Switch to your destination app and press ⌘V."
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            // Cancel if a newer action or an external copy replaced this transaction.
            guard self.pasteOperation == operation, NSPasteboard.general.changeCount == clipboardGeneration else { return }
            // Never send a paste into a different application after a focus race.
            if NSWorkspace.shared.frontmostApplication?.processIdentifier != target.processIdentifier { return }
            let source = CGEventSource(stateID: .hidSystemState)
            for isDown in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: isDown)
                event?.flags = .maskCommand
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    public func copyToClipboardOnly(item: PasteyItem) { copy(items: [item]) }
    public func copy(items: [PasteyItem]) {
        if write(items: items, plain: false) {
            PasteyWindowController.shared.hide()
            PasteyWindowController.shared.previousApplication?.activate(options: [])
        }
    }
    public func copyText(_ text: String) {
        pasteOperation = UUID()
        let pb = NSPasteboard.general
        let record = NSPasteboardItem()
        record.setString(text, forType: .string)
        record.setString("1", forType: PasteboardMonitor.internalType)
        pb.clearContents()
        if pb.writeObjects([record]) { PasteboardMonitor.shared.acknowledgeInternalWrite() }
    }

    @discardableResult
    func write(items: [PasteyItem], plain: Bool, pasteboard: NSPasteboard = .general) -> Bool {
        pasteOperation = UUID()
        notice = nil
        var objects: [NSPasteboardItem] = []
        if plain || (items.count > 1 && items.allSatisfy({ ![ItemType.image, .file].contains($0.rawType) })) {
            let record = NSPasteboardItem()
            record.setString(items.map(\.content).joined(separator: "\n"), forType: .string)
            objects = [record]
        } else {
            for item in items {
                if let records = item.pasteboardRecords, !records.isEmpty {
                    for saved in records {
                        let record = NSPasteboardItem()
                        for (type, data) in saved.representations { record.setData(data, forType: .init(type)) }
                        objects.append(record)
                    }
                } else {
                    let record = NSPasteboardItem()
                    if let data = item.imageData, item.rawType == .image {
                        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { record.setData(data, forType: .png) }
                        else { record.setData(NSImage(data: data)?.tiffRepresentation ?? data, forType: .tiff) }
                    } else if let urls = item.fileURLs, !urls.isEmpty {
                        for url in urls {
                            let file = NSPasteboardItem()
                            file.setString(url, forType: .fileURL)
                            objects.append(file)
                        }
                        continue
                    } else { record.setString(item.content, forType: .string) }
                    objects.append(record)
                }
            }
        }
        guard !objects.isEmpty else { return false }
        objects[0].setString("1", forType: PasteboardMonitor.internalType)
        pasteboard.clearContents()
        guard pasteboard.writeObjects(objects) else { notice = "Couldn’t write this item to the clipboard."; return false }
        if pasteboard === NSPasteboard.general { PasteboardMonitor.shared.acknowledgeInternalWrite() }
        return true
    }
}
