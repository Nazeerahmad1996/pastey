import SwiftUI
import AppKit
import UniformTypeIdentifiers

public struct PasteyShelfView: View {
    @EnvironmentObject var storage: StorageManager
    @ObservedObject private var monitor = PasteboardMonitor.shared
    @ObservedObject private var quickPaste = QuickPasteManager.shared
    @ObservedObject private var hotkey = HotkeyManager.shared
    @ObservedObject private var stack = PasteStackManager.shared
    @ObservedObject private var ocr = OCRIndexer.shared
    @Environment(\.colorScheme) private var scheme
    @ViewState private var selectedIDs: Set<String> = []
    @ViewState private var focusedID: String?
    @ViewState private var sourceFilter = ""
    @ViewState private var dateDays = 0
    @ViewState private var boardSheet = false
    @ViewState private var editedBoard: Pinboard?
    @ViewState private var boardName = ""
    @ViewState private var boardColor = "#EF4444"
    @ViewState private var deletedItems: [PasteyItem] = []
    @ViewState private var searchOpen = false
    @FocusState private var searchFocused: Bool
    public init() {}

    private var visibleItems: [PasteyItem] {
        let query = storage.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let scope = query.isEmpty && storage.activePinboardId != "clipboard" ? storage.orderedItems(inPinboardID: storage.activePinboardId) : storage.items
        return scope.filter { item in
            if query.isEmpty && storage.activePinboardId != "clipboard" && item.pinboardId != storage.activePinboardId { return false }
            if let type = storage.selectedTypeFilter, type != item.rawType { return false }
            if !sourceFilter.isEmpty && sourceFilter != item.sourceAppName { return false }
            if dateDays > 0 && item.timestamp < Date().addingTimeInterval(-Double(dateDays) * 86400) { return false }
            let text = [item.title ?? "", item.content, item.sourceAppName, item.rawType.displayName, ocr.text(for: item)].joined(separator: " ")
            return tokens.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }
    private var selectedItems: [PasteyItem] { visibleItems.filter { selectedIDs.contains($0.id) } }
    private var focusedItem: PasteyItem? { visibleItems.first { $0.id == focusedID } ?? selectedItems.first }

    public var body: some View {
        VStack(spacing: 0) {
            toolbar.padding(.horizontal, 22).frame(height: 58)
            if let error = storage.storageError ?? monitor.captureError {
                Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).padding(.bottom, 4)
            }
            if visibleItems.isEmpty { emptyState.frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 22) {
                            ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                                Button { select(item) } label: {
                                    ClipCard(item: item, selected: selectedIDs.contains(item.id), index: index)
                                }
                                    .buttonStyle(.plain)
                                    .id(item.id)
                                    .simultaneousGesture(TapGesture(count: 2).onEnded { QuickPasteManager.shared.paste(item: item) })
                                    .contextMenu { itemMenu(item) }
                                    .onDrag { dragProvider(for: item) }
                                    .onDrop(of: [UTType(exportedAs: "com.pastey.clip.id")], isTargeted: nil) { providers in reorderDropped(providers, before: item) }
                                    .accessibilityLabel("\(item.title ?? item.rawType.displayName), \(item.sourceAppName), \(String(item.content.prefix(120)))")
                                    .accessibilityAddTraits(selectedIDs.contains(item.id) ? .isSelected : [])
                            }
                        }.padding(.horizontal, 22).padding(.top, 6).padding(.bottom, 6)
                    }
                    .onChange(of: focusedID) { id in
                        if let id { withAnimation(.easeOut(duration: 0.14)) { proxy.scrollTo(id, anchor: .center) } }
                    }
                }
            }
            footer.frame(height: 25).padding(.horizontal, 24)
        }
        .background((scheme == .dark ? Color.black : Color.white).opacity(scheme == .dark ? 0.27 : 0.22))
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.white.opacity(0.22)))
        .background(ShelfKeyHandler(handler: handleKey))
        .sheet(isPresented: $boardSheet) { pinboardEditor }
        .onChange(of: storage.searchText) { _ in resetSelection() }
        .onChange(of: storage.activePinboardId) { _ in resetSelection() }
        .onChange(of: storage.selectedTypeFilter) { _ in resetSelection() }
        .onChange(of: sourceFilter) { _ in resetSelection() }
        .onChange(of: dateDays) { _ in resetSelection() }
        .onChange(of: visibleItems.map(\.id)) { _ in
            selectedIDs.formIntersection(Set(visibleItems.map(\.id)))
            if selectedIDs.isEmpty { resetSelection() }
            else if !visibleItems.contains(where: { $0.id == focusedID }) { focusedID = visibleItems.first(where: { selectedIDs.contains($0.id) })?.id }
        }
        .onReceive(NotificationCenter.default.publisher(for: .pasteyShelfShown)) { _ in
            if selectedIDs.isEmpty { resetSelection() }
        }
        .onAppear { resetSelection() }
    }

    private var toolbar: some View {
        HStack(spacing: 14) {
            Button { SettingsWindow.shared.show() } label: {
                Image(systemName: "clipboard.fill").font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.orange).frame(width: 26, height: 28)
            }.buttonStyle(.plain).help("Pastey Settings")
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 15))
                    if searchOpen || !storage.searchText.isEmpty {
                        TextField("Search all history", text: $storage.searchText)
                            .textFieldStyle(.plain).frame(width: 180).focused($searchFocused)
                            .onSubmit { searchFocused = false; NSApp.keyWindow?.makeFirstResponder(nil) }
                        Button { storage.searchText = ""; searchFocused = false; searchOpen = false } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain)
                    }
                }
                .contentShape(Rectangle()).onTapGesture { openSearch() }
                .help("Search (⌘F)")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        ForEach(storage.pinboards) { board in
                            Button {
                                storage.activePinboardId = board.id
                                storage.searchText = ""
                                searchFocused = false
                                searchOpen = false
                            } label: {
                                HStack(spacing: 6) {
                                    if board.isSystem { Image(systemName: "clock.arrow.circlepath").font(.system(size: 12)) }
                                    else { Circle().fill(board.color).frame(width: 9, height: 9) }
                                    Text(board.name).lineLimit(1).font(.system(size: 12, weight: .medium))
                                }.padding(.horizontal, 11).frame(height: 31)
                                    .background(storage.activePinboardId == board.id ? Color.primary.opacity(0.11) : .clear, in: Capsule())
                            }.buttonStyle(.plain)
                                .contextMenu { boardMenu(board) }
                                .onDrop(of: [UTType(exportedAs: "com.pastey.clip.id")], isTargeted: nil) { providers in pinDropped(providers, to: board) }
                        }
                    }
                }.fixedSize(horizontal: false, vertical: true).frame(maxWidth: 820)
                Button { editBoard(nil) } label: { Image(systemName: "plus").font(.system(size: 17, weight: .light)) }
                    .buttonStyle(.plain).help("Create Pinboard (⇧⌘N)")
            }.frame(maxWidth: 1080)
            Spacer(minLength: 0)
            Menu {
                Picker("Content Type", selection: $storage.selectedTypeFilter) {
                    Text("All Types").tag(nil as ItemType?)
                    ForEach(ItemType.allCases, id: \.self) { Text($0.displayName).tag(Optional($0)) }
                }
                Picker("Source App", selection: $sourceFilter) {
                    Text("All Apps").tag("")
                    ForEach(Array(Set(storage.items.map(\.sourceAppName))).sorted(), id: \.self) { Text($0).tag($0) }
                }
                Picker("Copied", selection: $dateDays) {
                    Text("Any Time").tag(0); Text("Today").tag(1); Text("Last Week").tag(7); Text("Last Month").tag(30)
                }
                Button("Reset Filters") { storage.selectedTypeFilter = nil; sourceFilter = ""; dateDays = 0 }
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle\(storage.selectedTypeFilter != nil || !sourceFilter.isEmpty || dateDays > 0 ? ".fill" : "")")
                    .font(.system(size: 17))
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Filter history")
            Menu {
                Button("Settings…") { SettingsWindow.shared.show() }
                Button(monitor.isPaused ? "Resume Capture" : "Pause Capture") { monitor.isPaused.toggle() }
                Button("New Text Clip…") { createTextClip() }
                Divider()
                Button("Clear Unpinned History…") { confirmClearHistory() }
                if !deletedItems.isEmpty { Button("Undo Delete") { undoDelete() } }
                Divider()
                Button("Quit Pastey") { NSApp.terminate(nil) }
            } label: { Image(systemName: "ellipsis").font(.system(size: 18)) }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
    }
    private var footer: some View {
        HStack(spacing: 8) {
            if stack.isActive {
                Label("\(stack.remainingCount) in queue", systemImage: "square.stack").foregroundStyle(.blue)
                Button("Reverse") { stack.reverse() }.buttonStyle(.plain)
                Button("Stop") { stack.stop(); quickPaste.notice = nil }.buttonStyle(.plain)
            } else if monitor.isPaused { Label("Capture paused", systemImage: "pause.circle.fill").foregroundStyle(.orange) }
            else { Circle().fill(.green).frame(width: 5, height: 5); Text("\(visibleItems.count) \(visibleItems.count == 1 ? "item" : "items")") }
            if !storage.searchText.isEmpty { Text("in all history").foregroundStyle(.secondary) }
            if selectedIDs.count > 1 { Text("· \(selectedIDs.count) selected") }
            Spacer()
            if let notice = quickPaste.notice { Text(notice).lineLimit(1).help(notice) }
            else if let warning = hotkey.shortcutWarning { Text(warning).lineLimit(1).help(warning) }
            else { Text("← → Select    ↵ Paste    ⇧↵ Plain Text    Space Preview    ⌘1–9 Quick Paste") }
        }.font(.system(size: 10)).foregroundStyle(.secondary)
    }
    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: storage.searchText.isEmpty ? "doc.on.clipboard" : "magnifyingglass").font(.system(size: 35, weight: .ultraLight)).foregroundStyle(.secondary)
            Text(storage.items.isEmpty ? "Everything you copy, right here." : "No matching clips").font(.system(size: 17, weight: .medium))
            Text(storage.items.isEmpty ? "Copy text, links, images or files to get started. Open Pastey with \(hotkey.displayShortcut)." : "Try another search or reset the filters.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder private func itemMenu(_ item: PasteyItem) -> some View {
        Button("Paste") { QuickPasteManager.shared.paste(items: actionItems(item)) }
        Button("Paste in Sequence") { PasteStackManager.shared.start(items: actionItems(item)) }
        Button("Paste as Plain Text") { QuickPasteManager.shared.paste(items: actionItems(item), asPlainText: true) }
        Button("Copy") { QuickPasteManager.shared.copy(items: actionItems(item)) }
        Divider()
        Button("Preview / Edit…") { ItemInspector.shared.show(item: item) }
        Menu("Pin to") {
            ForEach(storage.pinboards.filter { !$0.isSystem }) { board in
                Button(board.name) { for clip in actionItems(item) { storage.pinItem(id: clip.id, toPinboardId: board.id) } }
            }
            Button("New Pinboard…") { editBoard(nil) }
        }
        if item.pinboardId != nil { Button("Unpin") { for clip in actionItems(item) { storage.pinItem(id: clip.id, toPinboardId: nil) } } }
        Divider()
        Button("Delete", role: .destructive) { delete(actionItems(item)) }
    }
    @ViewBuilder private func boardMenu(_ board: Pinboard) -> some View {
        if !board.isSystem {
            Button("Rename / Color…") { editBoard(board) }
            Button("Move Left") { storage.movePinboard(id: board.id, offset: -1) }
            Button("Move Right") { storage.movePinboard(id: board.id, offset: 1) }
            Divider()
            Button("Remove Pinboard…", role: .destructive) {
                let alert = NSAlert(); alert.messageText = "Remove “\(board.name)”?"
                alert.informativeText = "Its clips will stay in your clipboard history."
                alert.addButton(withTitle: "Remove Pinboard"); alert.addButton(withTitle: "Cancel")
                PasteyWindowController.shared.isPresentingAuxiliaryWindow = true
                if alert.runModal() == .alertFirstButtonReturn { storage.deletePinboard(id: board.id) }
                PasteyWindowController.shared.isPresentingAuxiliaryWindow = false
            }
        }
    }
    private var pinboardEditor: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(editedBoard == nil ? "New Pinboard" : "Edit Pinboard").font(.title2.weight(.semibold))
            TextField("Pinboard name", text: $boardName).textFieldStyle(.roundedBorder)
            HStack(spacing: 14) {
                ForEach(["#EF4444", "#F59E0B", "#EAB308", "#22C55E", "#3B82F6", "#A855F7", "#EC4899"], id: \.self) { hex in
                    Circle().fill(Color(hex: hex) ?? .gray).frame(width: 24, height: 24)
                        .overlay(Circle().strokeBorder(.white, lineWidth: boardColor == hex ? 3 : 0))
                        .onTapGesture { boardColor = hex }
                }
            }
            HStack {
                Spacer(); Button("Cancel") { boardSheet = false }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    if let board = editedBoard { storage.renamePinboard(id: board.id, name: boardName, colorHex: boardColor) }
                    else { storage.addPinboard(name: boardName, colorHex: boardColor) }
                    boardSheet = false
                }.keyboardShortcut(.defaultAction).disabled(boardName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }.padding(26).frame(width: 340)
    }
    private func editBoard(_ board: Pinboard?) {
        editedBoard = board; boardName = board?.name ?? ""; boardColor = board?.colorHex ?? "#EF4444"; boardSheet = true
    }
    private func actionItems(_ item: PasteyItem) -> [PasteyItem] { selectedIDs.contains(item.id) ? selectedItems : [item] }
    private func openSearch() {
        searchOpen = true
        DispatchQueue.main.async { searchFocused = true }
    }
    private func resetSelection() {
        focusedID = visibleItems.first?.id
        selectedIDs = Set(visibleItems.prefix(1).map(\.id))
    }
    private func select(_ item: PasteyItem) {
        searchFocused = false; NSApp.keyWindow?.makeFirstResponder(nil)
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selectedIDs.contains(item.id) { selectedIDs.remove(item.id) } else { selectedIDs.insert(item.id) }
        } else if flags.contains(.shift), let start = visibleItems.firstIndex(where: { $0.id == focusedID }), let end = visibleItems.firstIndex(where: { $0.id == item.id }) {
            selectedIDs.formUnion(visibleItems[min(start,end)...max(start,end)].map(\.id))
        } else { selectedIDs = [item.id] }
        focusedID = item.id
    }
    private func handleKey(_ event: NSEvent) -> Bool {
        guard !boardSheet else { return false }
        let command = event.modifierFlags.contains(.command)
        let shift = event.modifierFlags.contains(.shift)
        let editing = event.window?.firstResponder is NSTextView
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if command && chars == "f" { openSearch(); return true }
        if event.keyCode == 53 {
            if searchOpen || !storage.searchText.isEmpty { storage.searchText = ""; searchFocused = false; searchOpen = false; NSApp.keyWindow?.makeFirstResponder(nil) }
            else { PasteyWindowController.shared.hide() }; return true
        }
        if command && shift && chars == "n" { editBoard(nil); return true }
        if command, let number = Int(chars), (1...9).contains(number), visibleItems.count >= number {
            QuickPasteManager.shared.paste(item: visibleItems[number-1], asPlainText: shift); return true
        }
        if editing { return false }
        if command && chars == "c" { QuickPasteManager.shared.copy(items: selectedItems); return true }
        if command && chars == "a" { selectedIDs = Set(visibleItems.map(\.id)); return true }
        if command && chars == "z" { undoDelete(); return true }
        if command && chars == "e", let item = focusedItem { ItemInspector.shared.show(item: item, editing: true); return true }
        if event.keyCode == 36 || event.keyCode == 76 { QuickPasteManager.shared.paste(items: selectedItems, asPlainText: shift); return true }
        if event.keyCode == 49, let item = focusedItem { ItemInspector.shared.show(item: item); return true }
        if event.keyCode == 51 || event.keyCode == 117 { delete(selectedItems); return true }
        if event.keyCode == 123 || event.keyCode == 124 {
            guard !visibleItems.isEmpty else { return true }
            let index = visibleItems.firstIndex { $0.id == focusedID } ?? 0
            let next = max(0, min(visibleItems.count - 1, index + (event.keyCode == 123 ? -1 : 1)))
            focusedID = visibleItems[next].id
            if shift { selectedIDs.insert(visibleItems[next].id) } else { selectedIDs = [visibleItems[next].id] }
            return true
        }
        if !command && !event.modifierFlags.contains(.control) && !chars.isEmpty && chars.unicodeScalars.allSatisfy({ !$0.properties.isWhitespace && $0.value >= 32 && $0.value < 0xF700 }) {
            storage.searchText += event.characters ?? chars; openSearch(); return true
        }
        return false
    }
    private func delete(_ items: [PasteyItem]) {
        guard !items.isEmpty else { return }
        deletedItems = items
        for item in items { storage.deleteItem(id: item.id) }
        resetSelection()
    }
    private func undoDelete() {
        for item in deletedItems.reversed() { storage.addItem(item) }; deletedItems = []; resetSelection()
    }
    private func confirmClearHistory() {
        let alert = NSAlert(); alert.messageText = "Clear unpinned clipboard history?"
        alert.informativeText = "Pinned clips will be kept. You can undo this while Pastey stays open."
        alert.addButton(withTitle: "Clear History"); alert.addButton(withTitle: "Cancel")
        PasteyWindowController.shared.isPresentingAuxiliaryWindow = true
        if alert.runModal() == .alertFirstButtonReturn { deletedItems = storage.items.filter { $0.pinboardId == nil }; storage.clearHistory() }
        PasteyWindowController.shared.isPresentingAuxiliaryWindow = false
    }
    private func createTextClip() {
        let item = PasteyItem(content: "", rawType: .text, checksum: UUID().uuidString, sourceAppName: "Pastey")
        storage.addItem(item); ItemInspector.shared.show(item: item, editing: true)
    }
    private func dragProvider(for item: PasteyItem) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: "com.pastey.clip.id", visibility: .ownProcess) { completion in
            completion(Data(item.id.utf8), nil); return nil
        }
        if let record = item.pasteboardRecords?.first {
            for (type, data) in record.representations {
                provider.registerDataRepresentation(forTypeIdentifier: type, visibility: .all) { completion in
                    completion(data, nil); return nil
                }
            }
        } else if let data = item.imageData {
            provider.registerDataRepresentation(forTypeIdentifier: UTType.tiff.identifier, visibility: .all) { completion in
                completion(NSImage(data: data)?.tiffRepresentation ?? data, nil); return nil
            }
        } else {
            provider.registerDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier, visibility: .all) { completion in
                completion(Data(item.content.utf8), nil); return nil
            }
        }
        return provider
    }
    private func reorderDropped(_ providers: [NSItemProvider], before item: PasteyItem) -> Bool {
        let board = storage.activePinboardId
        guard board != "clipboard", storage.searchText.isEmpty, let provider = providers.first,
              provider.hasItemConformingToTypeIdentifier("com.pastey.clip.id") else { return false }
        provider.loadDataRepresentation(forTypeIdentifier: "com.pastey.clip.id") { data, _ in
            guard let data, let id = String(data: data, encoding: .utf8), id != item.id else { return }
            DispatchQueue.main.async { storage.reorderPinnedItem(id: id, beforeID: item.id, pinboardID: board) }
        }
        return true
    }
    private func pinDropped(_ providers: [NSItemProvider], to board: Pinboard) -> Bool {
        guard let provider = providers.first, provider.hasItemConformingToTypeIdentifier("com.pastey.clip.id") else { return false }
        provider.loadDataRepresentation(forTypeIdentifier: "com.pastey.clip.id") { data, _ in
            guard let data, let id = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async {
                let ids = selectedIDs.contains(id) ? selectedIDs : [id]
                for id in ids { storage.pinItem(id: id, toPinboardId: board.isSystem ? nil : board.id) }
            }
        }; return true
    }
}

private struct ClipCard: View {
    let item: PasteyItem
    let selected: Bool
    let index: Int
    @Environment(\.colorScheme) private var scheme
    @ViewState private var hovered = false
    @ObservedObject private var links = LinkPreviewStore.shared
    private var icon: NSImage? {
        guard let id = item.sourceBundleId, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
    private var headerColor: Color {
        switch item.rawType {
        case .link: return Color(red: 0.18, green: 0.48, blue: 0.94)
        case .image: return Color(red: 0.3, green: 0.31, blue: 0.65)
        case .file: return Color(red: 0.28, green: 0.58, blue: 0.86)
        default: return Color(red: 0.16, green: 0.20, blue: 0.35)
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title ?? item.rawType.displayName).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(item.relativeTime).font(.system(size: 11)).opacity(0.76)
                }.padding(.leading, 13)
                Spacer(minLength: 4)
                if let icon { Image(nsImage: icon).resizable().scaledToFit().frame(width: 49, height: 49) }
                else { Image(systemName: typeSymbol).font(.system(size: 24, weight: .light)).opacity(0.8).frame(width: 49, height: 49) }
            }.foregroundStyle(.white).frame(height: 49).background(headerColor)
            cardBody.frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 5) {
                if item.pinboardId != nil { Image(systemName: "pin.fill").font(.system(size: 8)) }
                Text(footerText).lineLimit(1)
                Spacer(minLength: 0)
                if hovered && index < 9 { Text("⌘\(index + 1)").monospaced() }
            }.font(.system(size: 10)).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.bottom, 10)
        }
        .frame(width: 232, height: 242)
        .background(scheme == .dark ? Color(red: 0.075, green: 0.075, blue: 0.08) : .white)
        .clipShape(RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(selected ? Color.accentColor : .primary.opacity(hovered ? 0.2 : 0.04), lineWidth: selected ? 3 : 1))
        .shadow(color: .black.opacity(selected ? 0.17 : 0.07), radius: selected ? 9 : 3, y: 2)
        .onHover { hovered = $0 }
        .onAppear { if item.rawType == .link { links.request(item.content) } }
        .onReceive(NotificationCenter.default.publisher(for: .init("pastey.linkPreviewsChanged"))) { _ in if item.rawType == .link { links.request(item.content) } }
    }
    private var typeSymbol: String {
        switch item.rawType {
        case .text: return "text.alignleft"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .color: return "paintpalette"
        case .link: return "link"
        case .image: return "photo"
        case .file: return "doc.on.doc"
        }
    }
    @ViewBuilder private var cardBody: some View {
        switch item.rawType {
        case .image:
            if let data = item.imageData, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFit().padding(6)
            } else { Image(systemName: "photo").font(.system(size: 42)).foregroundStyle(.secondary) }
        case .color:
            VStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 9).fill(Color(hex: item.colorHex ?? item.content) ?? .gray).frame(height: 76)
                Text(item.colorHex ?? item.content).font(.system(size: 17, weight: .medium, design: .monospaced))
            }.padding(15)
        case .file:
            VStack(spacing: 8) {
                if let path = item.fileURLs?.first.flatMap({ URL(string: $0)?.path }) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().scaledToFit().frame(height: 65)
                } else { Image(systemName: "doc.on.doc").font(.largeTitle) }
                Text(item.content).font(.system(size: 12, weight: .medium)).lineLimit(3).multilineTextAlignment(.center)
            }.padding(12)
        case .link:
            VStack(alignment: .leading, spacing: 14) {
                if let image = links.previews[item.content]?.image {
                    Image(nsImage: image).resizable().scaledToFill().frame(height: 79).clipped().clipShape(RoundedRectangle(cornerRadius: 5))
                } else { HStack { Image(systemName: "globe").font(.system(size: 32, weight: .ultraLight)).foregroundStyle(headerColor); Spacer() } }
                Text(links.previews[item.content]?.title ?? item.title ?? URL(string: item.content)?.host ?? "Link").font(.system(size: 14, weight: .semibold)).lineLimit(2)
                Text(item.content).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(3).textSelection(.disabled)
                Spacer(minLength: 0)
            }.padding(13)
        case .text, .code:
            VStack(alignment: .leading) {
                Text(String(item.content.prefix(4000))).font(.system(size: 13, design: item.rawType == .code ? .monospaced : .default))
                    .lineSpacing(3).lineLimit(7).frame(maxWidth: .infinity, alignment: .topLeading)
                Spacer(minLength: 0)
            }.padding(13)
        }
    }
    private var footerText: String {
        switch item.rawType {
        case .image: return item.imageDimensions ?? "Image"
        case .file: return "\(item.fileURLs?.count ?? 1) file\((item.fileURLs?.count ?? 1) == 1 ? "" : "s")"
        case .link: return URL(string: item.content)?.host ?? "Link"
        default: return "\(item.characterCount.formatted()) characters"
        }
    }
}

private struct ShelfKeyHandler: NSViewRepresentable {
    var handler: (NSEvent) -> Bool
    final class Coordinator {
        var handler: (NSEvent) -> Bool
        weak var view: NSView?
        var monitor: Any?
        init(handler: @escaping (NSEvent) -> Bool) { self.handler = handler }
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
    func makeCoordinator() -> Coordinator { Coordinator(handler: handler) }
    func makeNSView(context: Context) -> NSView {
        let view = NSView(); context.coordinator.view = view
        let coordinator = context.coordinator
        coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak coordinator] event in
            guard let coordinator, event.window === coordinator.view?.window, event.window?.attachedSheet == nil else { return event }
            return coordinator.handler(event) ? nil : event
        }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { context.coordinator.handler = handler }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }; coordinator.monitor = nil }
}
