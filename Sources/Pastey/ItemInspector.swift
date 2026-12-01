import AppKit
import SwiftUI
import Vision

/// A reusable preview & edit window. Draft changes and newly created clips only
/// reach storage when Save is pressed (never leaving ghost empty clips on Cancel).
public final class ItemInspector: NSWindowController, NSWindowDelegate {
    public static let shared = ItemInspector()

    private init() {
        let previewWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        previewWindow.title = "Pastey · Preview"
        previewWindow.minSize = NSSize(width: 540, height: 440)
        previewWindow.isReleasedWhenClosed = false
        previewWindow.center()
        super.init(window: previewWindow)
        previewWindow.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("ItemInspector is created programmatically") }

    private func applyAppearance() {
        let appearance = UserDefaults.standard.string(forKey: "pastey.appearance") ?? "system"
        window?.appearance = appearance == "system" ? nil : NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
    }

    public func show(item: PasteyItem, editing: Bool = false, focusTitle: Bool = false) {
        let latest = StorageManager.shared.items.first(where: { $0.id == item.id }) ?? item
        PasteyWindowController.shared.capturePreviousApplication()
        PasteyWindowController.shared.hide()
        PasteyWindowController.shared.isPresentingAuxiliaryWindow = true
        applyAppearance()
        window?.contentView = NSHostingView(rootView: InspectorContent(item: latest, editing: editing, focusTitle: focusTitle, isNewDraft: false, draftPinboardID: nil))
        window?.title = "Pastey · \(editing ? (focusTitle ? "Rename" : "Edit") : "Preview")"
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func showNewTextClip(pinboardID: String? = nil) {
        PasteyWindowController.shared.capturePreviousApplication()
        PasteyWindowController.shared.hide()
        PasteyWindowController.shared.isPresentingAuxiliaryWindow = true
        applyAppearance()
        let draft = PasteyItem(content: "", rawType: .text, checksum: UUID().uuidString, sourceAppName: "Pastey", pinboardId: pinboardID)
        window?.contentView = NSHostingView(rootView: InspectorContent(item: draft, editing: true, focusTitle: false, isNewDraft: true, draftPinboardID: pinboardID))
        window?.title = "Pastey · New Clip"
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func windowWillClose(_ notification: Notification) {
        PasteyWindowController.shared.isPresentingAuxiliaryWindow = false
    }
}

private struct InspectorContent: View {
    @ObservedObject private var storage = StorageManager.shared
    private let itemID: String
    private let isNewDraft: Bool
    private let draftPinboardID: String?
    private let initialFocusTitle: Bool
    private let draftTemplate: PasteyItem
    @ViewState private var draftTitle: String
    @ViewState private var draftContent: String
    @ViewState private var editing: Bool
    @StateObject private var recognition = InspectorRecognition()
    @FocusState private var contentFocused: Bool
    @FocusState private var titleFocused: Bool

    init(item: PasteyItem, editing: Bool, focusTitle: Bool, isNewDraft: Bool, draftPinboardID: String?) {
        self.itemID = item.id
        self.isNewDraft = isNewDraft
        self.draftPinboardID = draftPinboardID
        self.initialFocusTitle = focusTitle
        self.draftTemplate = item
        _draftTitle = State(initialValue: item.title ?? "")
        _draftContent = State(initialValue: item.content)
        _editing = State(initialValue: editing)
    }

    private var item: PasteyItem? {
        if isNewDraft { return draftTemplate }
        return storage.items.first(where: { $0.id == itemID })
    }
    private var isText: Bool { item.map { $0.rawType != .image && $0.rawType != .file } ?? false }
    private var hasChanges: Bool {
        if isNewDraft { return !draftContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard let item else { return false }
        return draftTitle != (item.title ?? "") || (isText && draftContent != item.content)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let item {
                header(item)
                Divider()
                content(item)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let error = storage.storageError {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 8)
                }
                Divider()
                footer(item)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "doc.badge.ellipsis").font(.system(size: 36)).foregroundColor(.secondary)
                    Text("This item is no longer in your history.").font(.headline)
                    Button("Close") { ItemInspector.shared.close() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if editing {
                DispatchQueue.main.async {
                    if initialFocusTitle || !isText { titleFocused = true }
                    else { contentFocused = true }
                }
            }
        }
        .onChange(of: item?.content) { value in
            if !editing, let value { draftContent = value }
        }
        .onChange(of: item?.title) { value in
            if !editing { draftTitle = value ?? "" }
        }
        .onDisappear { recognition.cancel() }
    }

    private func header(_ item: PasteyItem) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(VisualCache.shared.brandColor(forBundleID: item.sourceBundleId, fallbackType: item.rawType))
                Image(systemName: typeSymbol(item.rawType))
                    .font(.system(size: 21, weight: .medium))
                    .foregroundColor(.white)
            }
            .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 5) {
                if editing {
                    TextField("Add a title", text: $draftTitle)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 16, weight: .semibold))
                        .focused($titleFocused)
                        .accessibilityLabel("Item title")
                } else {
                    Text(item.title ?? item.rawType.displayName)
                        .font(.system(size: 18, weight: .semibold))
                        .textSelection(.enabled)
                        .lineLimit(2)
                }
                HStack(spacing: 6) {
                    Text(isNewDraft ? "New Clip" : item.sourceAppName)
                    Text("·")
                    Text(item.timestamp, style: .date)
                    Text(item.timestamp, style: .time)
                }
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            }
            Spacer(minLength: 8)
            if !editing {
                Button { beginEditing(item) } label: {
                    Label(isText ? "Edit" : "Rename", systemImage: "pencil")
                }
                .keyboardShortcut("e", modifiers: .command)
            }
        }
        .padding(20)
    }

    @ViewBuilder private func content(_ item: PasteyItem) -> some View {
        switch item.rawType {
        case .image:
            imageContent(item)
        case .file:
            fileContent(item)
        case .text, .code, .color, .link:
            VStack(alignment: .leading, spacing: 12) {
                if item.rawType == .color {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(hex: editing ? draftContent : (item.colorHex ?? item.content)) ?? .gray)
                        .frame(height: 88)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.12)))
                }
                if item.rawType == .link, !editing,
                   let url = URL(string: item.content.trimmingCharacters(in: .whitespacesAndNewlines)),
                   ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
                    Button { NSWorkspace.shared.open(url) } label: {
                        Label("Open \(url.host ?? "link")", systemImage: "arrow.up.right.square")
                    }
                    .keyboardShortcut("o", modifiers: .command)
                }
                if editing {
                    TextEditor(text: $draftContent)
                        .font(.system(size: 14, design: item.rawType == .code ? .monospaced : .default))
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .background(Color.primary.opacity(0.04))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.12)))
                        .focused($contentFocused)
                        .accessibilityLabel("Item content")
                    if !isNewDraft {
                        Text("Saving content edits replaces the original formatting with plain text.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                } else {
                    InspectorTextPreview(item: item)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
    }

    private func imageContent(_ item: PasteyItem) -> some View {
        VStack(spacing: 14) {
            if let image = InspectorRecognition.image(for: item) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                Label("The image preview is unavailable.", systemImage: "photo")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(spacing: 12) {
                Text(item.imageDimensions ?? "Image")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                if recognition.isRunning { ProgressView().controlSize(.small) }
                Button(recognition.isRunning ? "Recognizing…" : "Recognize Text") {
                    recognition.recognize(item)
                }
                .disabled(recognition.isRunning || InspectorRecognition.image(for: item) == nil)
                if !recognition.text.isEmpty {
                    Button("Copy Text") { QuickPasteManager.shared.copyText(recognition.text) }
                }
            }
            if let message = recognition.message {
                Text(message).font(.caption).foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !recognition.text.isEmpty {
                ScrollView {
                    Text(recognition.text)
                        .font(.system(size: 13))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .frame(height: 116)
                .background(Color.primary.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(20)
    }

    private func fileContent(_ item: PasteyItem) -> some View {
        ScrollView {
            VStack(spacing: 10) {
                ForEach(fileURLs(item), id: \.absoluteString) { url in
                    HStack(spacing: 12) {
                        Image(nsImage: VisualCache.shared.fileIcon(forPath: url.path))
                            .resizable().frame(width: 38, height: 38)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(url.lastPathComponent).font(.system(size: 14, weight: .medium))
                            Text(url.path).font(.caption).foregroundColor(.secondary).textSelection(.enabled)
                            if !FileManager.default.fileExists(atPath: url.path) {
                                Text("Original file is no longer available.").font(.caption).foregroundColor(.orange)
                            }
                        }
                        Spacer()
                        Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            .disabled(!FileManager.default.fileExists(atPath: url.path))
                    }
                    .padding(14)
                    .background(Color.primary.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                if fileURLs(item).isEmpty {
                    Text(item.content).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(20)
        }
    }

    private func footer(_ item: PasteyItem) -> some View {
        HStack(spacing: 10) {
            if isText {
                Text("\((editing ? draftContent : item.content).count.formatted()) characters")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if editing {
                Button("Cancel") {
                    if isNewDraft {
                        ItemInspector.shared.close()
                    } else {
                        draftTitle = item.title ?? ""
                        draftContent = item.content
                        editing = false
                    }
                }
                .keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!hasChanges)
            } else {
                Button("Copy") {
                    ItemInspector.shared.close()
                    QuickPasteManager.shared.copyToClipboardOnly(item: item)
                }
                if isText {
                    Button("Paste as Text") {
                        ItemInspector.shared.close()
                        QuickPasteManager.shared.paste(item: item, asPlainText: true)
                    }
                }
                Button("Paste") {
                    ItemInspector.shared.close()
                    QuickPasteManager.shared.paste(item: item)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func beginEditing(_ item: PasteyItem) {
        draftTitle = item.title ?? ""
        draftContent = item.content
        editing = true
        if isText { contentFocused = true }
    }

    private func save() {
        if isNewDraft {
            let trimmedTitle = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let record = PasteboardRecord(representations: ["public.utf8-plain-text": Data(draftContent.utf8)])
            let classified = PasteboardMonitor.classifyContent(draftContent.trimmingCharacters(in: .whitespacesAndNewlines))
            let newItem = PasteyItem(
                title: trimmedTitle.isEmpty ? nil : trimmedTitle,
                content: draftContent,
                rawType: classified.0,
                checksum: PasteboardMonitor.checksum(for: [record]),
                sourceAppName: "Pastey",
                pinboardId: draftPinboardID,
                colorHex: classified.1,
                pasteboardRecords: [record]
            )
            storage.addItem(newItem)
            ItemInspector.shared.close()
            return
        }
        guard let item else { return }
        if draftTitle != (item.title ?? "") { storage.updateTitle(id: itemID, newTitle: draftTitle) }
        if isText && draftContent != item.content { storage.updateContent(id: itemID, content: draftContent) }
        if storage.storageError == nil { editing = false }
    }

    private func fileURLs(_ item: PasteyItem) -> [URL] {
        (item.fileURLs ?? []).compactMap { value in
            guard let url = URL(string: value), url.isFileURL else { return nil }
            return url
        }
    }

    private func typeSymbol(_ type: ItemType) -> String {
        switch type {
        case .text: return "text.alignleft"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .color: return "paintpalette"
        case .link: return "link"
        case .image: return "photo"
        case .file: return "doc.on.doc"
        }
    }
}

/// AppKit gives long and formatted text a selectable, full-fidelity read preview.
private struct InspectorTextPreview: NSViewRepresentable {
    let item: PasteyItem

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let text = NSTextView()
        text.isEditable = false
        text.isSelectable = true
        text.drawsBackground = false
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.textContainerInset = NSSize(width: 8, height: 8)
        text.textContainer?.widthTracksTextView = true
        text.setAccessibilityLabel("Full clipboard content")
        scroll.documentView = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let text = scroll.documentView as? NSTextView else { return }
        text.textStorage?.setAttributedString(attributedContent())
    }

    private func attributedContent() -> NSAttributedString {
        for record in item.pasteboardRecords ?? [] {
            if let data = record.representations[NSPasteboard.PasteboardType.rtf.rawValue],
               let rich = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) {
                return rich
            }
        }
        // HTML is deliberately not decoded here: its parser can resolve external resources.
        // Its original bytes are still retained for pasting into the receiving application.
        let font = item.rawType == .code ? NSFont.monospacedSystemFont(ofSize: 14, weight: .regular) : NSFont.systemFont(ofSize: 14)
        return NSAttributedString(string: item.content, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
    }
}

private final class InspectorRecognition: ObservableObject {
    @Published var text = ""
    @Published var message: String?
    @Published var isRunning = false
    private var request: VNRecognizeTextRequest?
    private var generation = UUID()

    static func image(for item: PasteyItem) -> NSImage? {
        if let data = item.imageData, let image = NSImage(data: data) { return image }
        for record in item.pasteboardRecords ?? [] {
            for type in [NSPasteboard.PasteboardType.png, .tiff] {
                if let data = record.representations[type.rawValue], let image = NSImage(data: data) { return image }
            }
        }
        return nil
    }

    func recognize(_ item: PasteyItem) {
        guard !isRunning, let image = Self.image(for: item),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let token = UUID()
        generation = token
        isRunning = true
        message = "Recognizing text on this Mac…"
        text = ""
        let recognition = VNRecognizeTextRequest()
        recognition.recognitionLevel = .accurate
        recognition.usesLanguageCorrection = true
        recognition.automaticallyDetectsLanguage = true
        request = recognition
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try VNImageRequestHandler(cgImage: cgImage).perform([recognition])
                let lines = (recognition.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
                DispatchQueue.main.async {
                    guard let self, self.generation == token else { return }
                    self.text = lines
                    self.message = lines.isEmpty ? "No readable text was found in this image." : "Text recognized on this Mac."
                    self.isRunning = false
                    self.request = nil
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.generation == token else { return }
                    self.message = "Text recognition could not finish: \(error.localizedDescription)"
                    self.isRunning = false
                    self.request = nil
                }
            }
        }
    }

    func cancel() {
        generation = UUID()
        request?.cancel()
        request = nil
        isRunning = false
    }
}
