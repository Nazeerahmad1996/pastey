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
    @ViewState private var sourceFilter: String? = nil
    @ViewState private var pinboardFilterID: String? = nil
    @ViewState private var dateFilter: DateFilter? = nil
    @ViewState private var boardSheet = false
    @ViewState private var editedBoard: Pinboard?
    @ViewState private var boardName = ""
    @ViewState private var boardColor = "#EF4444"
    @ViewState private var deletedItems: [PasteyItem] = []
    @ViewState private var searchOpen = false
    @ViewState private var filterPopoverOpen = false
    @ViewState private var highlightedSuggestionIndex: Int = 0
    @ViewState private var targetedBoardID: String? = nil
    @ViewState private var targetedDropItemID: String? = nil
    @FocusState private var searchFocused: Bool

    public init() {}

    private var hasActiveFilters: Bool {
        storage.selectedTypeFilter != nil || sourceFilter != nil || pinboardFilterID != nil || dateFilter != nil
    }

    private var isSearching: Bool {
        searchOpen || !storage.searchText.isEmpty || hasActiveFilters
    }

    private var activeCustomPinboard: Pinboard? {
        guard !isSearching, storage.activePinboardId != "clipboard" else { return nil }
        return storage.pinboards.first(where: { $0.id == storage.activePinboardId && !$0.isSystem })
    }

    private var availableApps: [(name: String, bundleID: String?)] {
        var seen: [String: String?] = [:]
        for item in storage.items {
            if seen[item.sourceAppName] == nil {
                seen[item.sourceAppName] = item.sourceBundleId
            }
        }
        return seen.map { (name: $0.key, bundleID: $0.value) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var autocompleteSuggestions: [SearchSuggestion] {
        guard searchFocused else { return [] }
        let raw = storage.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard raw.count >= 2 else { return [] }
        let token = raw.split(whereSeparator: \.isWhitespace).last.map(String.init) ?? raw
        let lower = token.lowercased()
        guard lower.count >= 2 else { return [] }

        var matches: [SearchSuggestion] = []
        if dateFilter == nil {
            for d in DateFilter.allCases where d.displayName.lowercased().contains(lower) {
                matches.append(SearchSuggestion(id: "date-\(d.rawValue)", label: d.displayName, kind: .date(d)))
            }
        }
        if storage.selectedTypeFilter == nil {
            for t in ItemType.allCases where t.displayName.lowercased().hasPrefix(lower) {
                matches.append(SearchSuggestion(id: "type-\(t.rawValue)", label: t.displayName, kind: .type(t)))
            }
        }
        if sourceFilter == nil {
            for app in availableApps where app.name.lowercased().contains(lower) {
                matches.append(SearchSuggestion(id: "app-\(app.name)", label: app.name, kind: .app(name: app.name, bundleID: app.bundleID)))
            }
        }
        if pinboardFilterID == nil {
            for board in storage.pinboards where !board.isSystem && board.name.lowercased().contains(lower) {
                matches.append(SearchSuggestion(id: "board-\(board.id)", label: board.name, kind: .pinboard(id: board.id, name: board.name, colorHex: board.colorHex)))
            }
        }
        return Array(matches.prefix(5))
    }

    private var visibleItems: [PasteyItem] {
        let query = storage.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let globalScope = !query.isEmpty || hasActiveFilters
        let scope = (!globalScope && storage.activePinboardId != "clipboard")
            ? storage.orderedItems(inPinboardID: storage.activePinboardId)
            : storage.items

        return scope.filter { item in
            if !globalScope && storage.activePinboardId != "clipboard" && item.pinboardId != storage.activePinboardId {
                return false
            }
            if let type = storage.selectedTypeFilter, type != item.rawType { return false }
            if let sourceFilter, sourceFilter != item.sourceAppName { return false }
            if let pinboardFilterID, pinboardFilterID != item.pinboardId { return false }
            if let dateFilter, !dateFilter.matches(item.timestamp) { return false }
            if tokens.isEmpty { return true }
            let searchable = [
                item.title ?? "",
                item.content,
                item.sourceAppName,
                item.rawType.displayName,
                item.colorHex ?? "",
                ocr.text(for: item)
            ].joined(separator: " ")
            return tokens.allSatisfy { searchable.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }

    private var selectedItems: [PasteyItem] { visibleItems.filter { selectedIDs.contains($0.id) } }
    private var focusedItem: PasteyItem? { visibleItems.first { $0.id == focusedID } ?? selectedItems.first }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            VStack(spacing: 0) {
                toolbar
                    .padding(.horizontal, 18)
                    .frame(height: 50)

                if let banner = activeStatusBanner {
                    banner
                        .padding(.horizontal, 20)
                        .padding(.bottom, 6)
                }

                if visibleItems.isEmpty {
                    emptyState
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 16) {
                                ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                                    HStack(spacing: 0) {
                                        if targetedDropItemID == item.id && activeCustomPinboard != nil {
                                            Capsule()
                                                .fill(Color.accentColor)
                                                .frame(width: 3, height: 210)
                                                .padding(.trailing, 8)
                                                .transition(.opacity)
                                        }
                                        Button { select(item) } label: {
                                            ClipCard(
                                                item: item,
                                                selected: selectedIDs.contains(item.id),
                                                index: index,
                                                pinboardColor: activeCustomPinboard?.color
                                            )
                                        }
                                        .buttonStyle(.plain)
                                        .id(item.id)
                                        .simultaneousGesture(TapGesture(count: 2).onEnded {
                                            QuickPasteManager.shared.paste(item: item)
                                        })
                                        .contextMenu { itemMenu(item) }
                                        .onDrag { dragProvider(for: item) }
                                        .onDrop(
                                            of: [UTType(exportedAs: "com.pastey.clip.id")],
                                            isTargeted: Binding(
                                                get: { targetedDropItemID == item.id },
                                                set: { targeted in
                                                    if targeted { targetedDropItemID = item.id }
                                                    else if targetedDropItemID == item.id { targetedDropItemID = nil }
                                                }
                                            )
                                        ) { providers in
                                            targetedDropItemID = nil
                                            return reorderDropped(providers, before: item)
                                        }
                                        .accessibilityLabel("\(item.title ?? item.rawType.displayName), \(item.sourceAppName), \(String(item.content.prefix(120)))")
                                        .accessibilityAddTraits(selectedIDs.contains(item.id) ? .isSelected : [])
                                    }
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.top, 2)
                            .padding(.bottom, 16)
                        }
                        .onChange(of: focusedID) { id in
                            if let id {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    proxy.scrollTo(id, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
        }
        .background((scheme == .dark ? Color.black : Color.white).opacity(scheme == .dark ? 0.14 : 0.12))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(scheme == .dark ? 0.14 : 0.08), lineWidth: 0.75)
        )
        .overlay(alignment: .top) {
            if !autocompleteSuggestions.isEmpty {
                autocompleteDropdown
                    .padding(.top, 46)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(ShelfKeyHandler(handler: handleKey))
        .sheet(isPresented: $boardSheet) { pinboardEditor }
        .onChange(of: storage.searchText) { _ in
            highlightedSuggestionIndex = 0
            resetSelection()
        }
        .onChange(of: storage.activePinboardId) { _ in resetSelection() }
        .onChange(of: storage.selectedTypeFilter) { _ in resetSelection() }
        .onChange(of: sourceFilter) { _ in resetSelection() }
        .onChange(of: pinboardFilterID) { _ in resetSelection() }
        .onChange(of: dateFilter) { _ in resetSelection() }
        .onChange(of: visibleItems.map(\.id)) { _ in
            selectedIDs.formIntersection(Set(visibleItems.map(\.id)))
            if selectedIDs.isEmpty { resetSelection() }
            else if !visibleItems.contains(where: { $0.id == focusedID }) {
                focusedID = visibleItems.first(where: { selectedIDs.contains($0.id) })?.id
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .pasteyShelfShown)) { _ in
            if selectedIDs.isEmpty { resetSelection() }
        }
        .onAppear { resetSelection() }
    }

    // MARK: - Top Toolbar (Clean Paste Layout)

    private var toolbar: some View {
        HStack(spacing: 12) {
            Spacer(minLength: 0)

            HStack(spacing: 10) {
                if isSearching {
                    expandedSearchPill
                    compactPinboardDots
                } else {
                    Button { openSearch() } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Power Search (⌘F)")

                    fullPinboardStrip

                    Button { editBoard(nil) } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Create Pinboard (⇧⌘N)")
                }
            }
            .animation(.easeOut(duration: 0.16), value: isSearching)

            Spacer(minLength: 0)

            Menu {
                Button("Settings…") { SettingsWindow.shared.show() }
                Button(monitor.isPaused ? "Resume Capture" : "Pause Capture") { monitor.isPaused.toggle() }
                Button("New Text Clip…") { createTextClip() }
                Divider()
                Button("Clear Unpinned History…") { confirmClearHistory() }
                if !deletedItems.isEmpty { Button("Undo Delete") { undoDelete() } }
                Divider()
                Button("Quit Pastey") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private var expandedSearchPill: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)

            if let date = dateFilter {
                searchTokenChip(label: date.displayName, icon: "calendar") { dateFilter = nil }
            }
            if let type = storage.selectedTypeFilter {
                searchTokenChip(label: type.displayName, icon: symbolForType(type)) { storage.selectedTypeFilter = nil }
            }
            if let app = sourceFilter {
                searchTokenChip(label: app, icon: "app") { sourceFilter = nil }
            }
            if let boardID = pinboardFilterID, let board = storage.pinboards.first(where: { $0.id == boardID }) {
                searchTokenChip(label: board.name, dotColor: board.color) { pinboardFilterID = nil }
            }

            TextField("Search", text: $storage.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .frame(minWidth: 110, maxWidth: 220)
                .focused($searchFocused)
                .onSubmit {
                    if !autocompleteSuggestions.isEmpty {
                        applySuggestion(autocompleteSuggestions[min(highlightedSuggestionIndex, autocompleteSuggestions.count - 1)])
                    } else {
                        searchFocused = false
                        NSApp.keyWindow?.makeFirstResponder(nil)
                    }
                }

            if !storage.searchText.isEmpty || hasActiveFilters {
                Button {
                    clearSearchAndFilters(closeBar: false)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear Search")
            }

            Button { filterPopoverOpen.toggle() } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(hasActiveFilters ? Color.accentColor : .secondary)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Filters")
            .popover(isPresented: $filterPopoverOpen, arrowEdge: .bottom) {
                PowerFilterPopover(
                    selectedType: $storage.selectedTypeFilter,
                    selectedApp: $sourceFilter,
                    selectedPinboardFilter: $pinboardFilterID,
                    selectedDate: $dateFilter,
                    availableApps: availableApps,
                    pinboards: storage.pinboards,
                    onClearAll: { clearFiltersOnly() }
                )
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(
            Capsule(style: .continuous)
                .fill(Color.primary.opacity(scheme == .dark ? 0.12 : 0.08))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(searchFocused ? Color.accentColor : Color.primary.opacity(0.14), lineWidth: searchFocused ? 1.75 : 0.75)
        )
    }

    private func searchTokenChip(label: String, icon: String? = nil, dotColor: Color? = nil, onRemove: @escaping () -> Void) -> some View {
        Button(action: onRemove) {
            HStack(spacing: 4) {
                if let dotColor {
                    Circle().fill(dotColor).frame(width: 7, height: 7)
                } else if let icon {
                    Image(systemName: icon).font(.system(size: 10))
                }
                Text(label).font(.system(size: 11, weight: .medium)).lineLimit(1)
            }
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(Color.primary.opacity(scheme == .dark ? 0.18 : 0.11), in: Capsule())
        }
        .buttonStyle(.plain)
        .help("Click to remove filter")
    }

    private var compactPinboardDots: some View {
        HStack(spacing: 8) {
            ForEach(storage.pinboards) { board in
                Button {
                    if board.isSystem {
                        clearSearchAndFilters(closeBar: true)
                        storage.activePinboardId = "clipboard"
                    } else {
                        pinboardFilterID = (pinboardFilterID == board.id) ? nil : board.id
                    }
                } label: {
                    if board.isSystem {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    } else {
                        Circle()
                            .fill(board.color)
                            .frame(width: 9, height: 9)
                            .overlay(
                                Circle()
                                    .strokeBorder(Color.primary, lineWidth: pinboardFilterID == board.id ? 1.5 : 0)
                                    .padding(-2)
                            )
                    }
                }
                .buttonStyle(.plain)
                .help(board.name)
            }
        }
        .padding(.leading, 4)
    }

    private var fullPinboardStrip: some View {
        ViewThatFits(in: .horizontal) {
            pinboardPillsRow
            ScrollView(.horizontal, showsIndicators: false) {
                pinboardPillsRow
            }
            .frame(maxWidth: 860)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var pinboardPillsRow: some View {
        HStack(spacing: 6) {
            ForEach(storage.pinboards) { board in
                let isActive = storage.activePinboardId == board.id
                let isDropTarget = targetedBoardID == board.id
                Button {
                    storage.activePinboardId = board.id
                    clearSearchAndFilters(closeBar: true)
                } label: {
                    HStack(spacing: 6) {
                        if board.isSystem {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 12, weight: .medium))
                        } else {
                            Circle().fill(board.color).frame(width: 8, height: 8)
                        }
                        Text(board.name)
                            .lineLimit(1)
                            .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 28)
                    .foregroundStyle(isActive ? .primary : .secondary)
                    .background(
                        Capsule(style: .continuous)
                            .fill(
                                isDropTarget
                                    ? Color.accentColor.opacity(0.28)
                                    : (isActive ? Color.primary.opacity(scheme == .dark ? 0.16 : 0.10) : .clear)
                            )
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(isDropTarget ? Color.accentColor : .clear, lineWidth: 1.5)
                    )
                }
                .buttonStyle(.plain)
                .contextMenu { boardMenu(board) }
                .onDrop(
                    of: [UTType(exportedAs: "com.pastey.clip.id")],
                    isTargeted: Binding(
                        get: { targetedBoardID == board.id },
                        set: { targeted in
                            if targeted { targetedBoardID = board.id }
                            else if targetedBoardID == board.id { targetedBoardID = nil }
                        }
                    )
                ) { providers in
                    targetedBoardID = nil
                    return pinDropped(providers, to: board)
                }
            }
        }
    }

    private var autocompleteDropdown: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(autocompleteSuggestions.enumerated()), id: \.element.id) { idx, suggestion in
                let active = idx == min(highlightedSuggestionIndex, autocompleteSuggestions.count - 1)
                Button { applySuggestion(suggestion) } label: {
                    HStack(spacing: 8) {
                        suggestionIcon(suggestion.kind)
                        Text(suggestion.label)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Spacer(minLength: 12)
                        Text(suggestionCategory(suggestion.kind))
                            .font(.system(size: 10))
                            .foregroundStyle(active ? .white.opacity(0.8) : .secondary)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .foregroundStyle(active ? .white : .primary)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(active ? Color.accentColor : .clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .frame(width: 240)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
    }

    @ViewBuilder
    private func suggestionIcon(_ kind: SearchSuggestion.Kind) -> some View {
        switch kind {
        case .type(let t):
            Image(systemName: symbolForType(t)).font(.system(size: 11))
        case .app(_, let bundleID):
            if let icon = VisualCache.shared.appIcon(forBundleID: bundleID) {
                Image(nsImage: icon).resizable().scaledToFit().frame(width: 14, height: 14)
            } else {
                Image(systemName: "app").font(.system(size: 11))
            }
        case .pinboard(_, _, let hex):
            Circle().fill(Color(hex: hex) ?? .gray).frame(width: 8, height: 8)
        case .date:
            Image(systemName: "calendar").font(.system(size: 11))
        }
    }

    private func suggestionCategory(_ kind: SearchSuggestion.Kind) -> String {
        switch kind {
        case .type: return "Type"
        case .app: return "App"
        case .pinboard: return "Pinboard"
        case .date: return "Date"
        }
    }

    private func applySuggestion(_ suggestion: SearchSuggestion) {
        switch suggestion.kind {
        case .type(let t): storage.selectedTypeFilter = t
        case .app(let name, _): sourceFilter = name
        case .pinboard(let id, _, _): pinboardFilterID = id
        case .date(let d): dateFilter = d
        }
        var parts = storage.searchText.split(whereSeparator: \.isWhitespace).map(String.init)
        if !parts.isEmpty { parts.removeLast() }
        storage.searchText = parts.joined(separator: " ")
        highlightedSuggestionIndex = 0
    }

    // MARK: - Transient Status Banner (Hidden During Normal Use)

    private var activeStatusBanner: AnyView? {
        if stack.isActive {
            return AnyView(
                HStack(spacing: 10) {
                    Label("\(stack.remainingCount) in paste queue — press ⌘V to paste next", systemImage: "square.stack.fill")
                        .foregroundStyle(.blue)
                    Spacer()
                    Button("Reverse") { stack.reverse() }.buttonStyle(.bordered).controlSize(.mini)
                    Button("Stop") { stack.stop(); quickPaste.notice = nil }.buttonStyle(.bordered).controlSize(.mini)
                }
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.blue.opacity(0.10), in: Capsule())
            )
        }
        if monitor.isPaused {
            return AnyView(
                HStack(spacing: 8) {
                    Label("Clipboard capture is paused", systemImage: "pause.circle.fill")
                        .foregroundStyle(.orange)
                    Button("Resume") { monitor.isPaused = false }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                }
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(Color.orange.opacity(0.12), in: Capsule())
            )
        }
        if let message = storage.storageError ?? monitor.captureError ?? quickPaste.notice ?? hotkey.shortcutWarning {
            return AnyView(
                HStack(spacing: 8) {
                    Label(message, systemImage: "info.circle")
                        .lineLimit(1)
                    if quickPaste.notice != nil {
                        Button { quickPaste.notice = nil } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.06), in: Capsule())
            )
        }
        return nil
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: isSearching ? "magnifyingglass" : "square.stack.3d.up")
                .font(.system(size: 32, weight: .ultraLight))
                .foregroundStyle(.secondary)
            Text(storage.items.isEmpty ? "Everything you copy, right here." : "No matching clips")
                .font(.system(size: 16, weight: .medium))
            Text(storage.items.isEmpty
                 ? "Copy text, links, colors, images or files to get started. Toggle with \(hotkey.displayShortcut)."
                 : "Try another search or clear your active filters.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Menus & Pinboard Editor

    @ViewBuilder private func itemMenu(_ item: PasteyItem) -> some View {
        let targets = actionItems(item)
        if isSearching || storage.activePinboardId != "clipboard" {
            Button("Show in Clipboard") { showInClipboard(item) }
            Divider()
        }
        if item.rawType == .link || item.rawType == .file {
            Button("Open") { openItem(item) }
        }
        let pasteLabel = PasteyWindowController.shared.previousApplicationName.map { "Paste to \($0)" } ?? "Paste"
        Button(pasteLabel) { QuickPasteManager.shared.paste(items: targets) }
        Button("Paste as Plain Text") { QuickPasteManager.shared.paste(items: targets, asPlainText: true) }
        Button("Paste in Sequence") { PasteStackManager.shared.start(items: targets) }
        Button("Copy") { QuickPasteManager.shared.copy(items: targets) }
        Divider()
        Button("Preview") { ItemInspector.shared.show(item: item) }
        Button("Edit") { ItemInspector.shared.show(item: item, editing: true) }
        Button("Rename") { ItemInspector.shared.show(item: item, editing: true, focusTitle: true) }
        Menu("Pin to") {
            ForEach(storage.pinboards.filter { !$0.isSystem }) { board in
                Button(board.name) { for clip in targets { storage.pinItem(id: clip.id, toPinboardId: board.id) } }
            }
            Divider()
            Button("New Pinboard…") { editBoard(nil) }
        }
        if item.pinboardId != nil {
            Button("Unpin") { for clip in targets { storage.pinItem(id: clip.id, toPinboardId: nil) } }
        }
        Divider()
        Button("Delete", role: .destructive) { delete(targets) }
    }

    @ViewBuilder private func boardMenu(_ board: Pinboard) -> some View {
        if !board.isSystem {
            Button("Rename / Color…") { editBoard(board) }
            Button("Move Left") { storage.movePinboard(id: board.id, offset: -1) }
            Button("Move Right") { storage.movePinboard(id: board.id, offset: 1) }
            Divider()
            Button("Remove Pinboard…", role: .destructive) {
                let alert = NSAlert()
                alert.messageText = "Remove “\(board.name)”?"
                alert.informativeText = "Its clips will stay in your clipboard history."
                alert.addButton(withTitle: "Remove Pinboard")
                alert.addButton(withTitle: "Cancel")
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
                Spacer()
                Button("Cancel") { boardSheet = false }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    if let board = editedBoard { storage.renamePinboard(id: board.id, name: boardName, colorHex: boardColor) }
                    else { storage.addPinboard(name: boardName, colorHex: boardColor) }
                    boardSheet = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(boardName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(26)
        .frame(width: 340)
    }

    // MARK: - Actions & Keyboard Navigation

    private func editBoard(_ board: Pinboard?) {
        editedBoard = board
        boardName = board?.name ?? ""
        boardColor = board?.colorHex ?? "#EF4444"
        boardSheet = true
    }

    private func actionItems(_ item: PasteyItem) -> [PasteyItem] {
        selectedIDs.contains(item.id) ? selectedItems : [item]
    }

    private func openSearch() {
        searchOpen = true
        DispatchQueue.main.async { searchFocused = true }
    }

    private func clearFiltersOnly() {
        storage.selectedTypeFilter = nil
        sourceFilter = nil
        pinboardFilterID = nil
        dateFilter = nil
    }

    private func clearSearchAndFilters(closeBar: Bool) {
        storage.searchText = ""
        clearFiltersOnly()
        filterPopoverOpen = false
        if closeBar {
            searchFocused = false
            searchOpen = false
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
    }

    private func showInClipboard(_ item: PasteyItem) {
        clearSearchAndFilters(closeBar: true)
        storage.activePinboardId = "clipboard"
        DispatchQueue.main.async {
            focusedID = item.id
            selectedIDs = [item.id]
        }
    }

    private func openItem(_ item: PasteyItem) {
        if item.rawType == .link,
           let url = URL(string: item.content.trimmingCharacters(in: .whitespacesAndNewlines)),
           ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            PasteyWindowController.shared.hide()
            NSWorkspace.shared.open(url)
        } else if item.rawType == .file,
                  let urls = item.fileURLs?.compactMap({ URL(string: $0) }).filter(\.isFileURL),
                  !urls.isEmpty {
            PasteyWindowController.shared.hide()
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
    }

    private func resetSelection() {
        focusedID = visibleItems.first?.id
        selectedIDs = Set(visibleItems.prefix(1).map(\.id))
    }

    private func select(_ item: PasteyItem) {
        searchFocused = false
        NSApp.keyWindow?.makeFirstResponder(nil)
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selectedIDs.contains(item.id) { selectedIDs.remove(item.id) } else { selectedIDs.insert(item.id) }
        } else if flags.contains(.shift),
                  let start = visibleItems.firstIndex(where: { $0.id == focusedID }),
                  let end = visibleItems.firstIndex(where: { $0.id == item.id }) {
            selectedIDs.formUnion(visibleItems[min(start, end)...max(start, end)].map(\.id))
        } else {
            selectedIDs = [item.id]
        }
        focusedID = item.id
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard !boardSheet else { return false }
        let command = event.modifierFlags.contains(.command)
        let shift = event.modifierFlags.contains(.shift)
        let editing = event.window?.firstResponder is NSTextView
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if command && chars == "f" { openSearch(); return true }
        if event.keyCode == 53 { // Escape
            if filterPopoverOpen {
                filterPopoverOpen = false
                return true
            }
            if isSearching {
                clearSearchAndFilters(closeBar: true)
            } else {
                PasteyWindowController.shared.hide()
            }
            return true
        }
        if command && shift && chars == "n" { editBoard(nil); return true }
        if command && !shift && chars == "n" { createTextClip(); return true }
        if command && chars == "g", let item = focusedItem, (isSearching || storage.activePinboardId != "clipboard") {
            showInClipboard(item)
            return true
        }
        if command, let number = Int(chars), (1...9).contains(number), visibleItems.count >= number {
            QuickPasteManager.shared.paste(item: visibleItems[number - 1], asPlainText: shift)
            return true
        }

        // Tab switches focus between search bar and results.
        if event.keyCode == 48 {
            if editing {
                searchFocused = false
                NSApp.keyWindow?.makeFirstResponder(nil)
            } else {
                openSearch()
            }
            return true
        }

        // While typing in search: Down arrow navigates autocomplete or jumps to results.
        if editing {
            if event.keyCode == 125 { // Down arrow
                if !autocompleteSuggestions.isEmpty {
                    highlightedSuggestionIndex = min(highlightedSuggestionIndex + 1, autocompleteSuggestions.count - 1)
                    return true
                } else {
                    searchFocused = false
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    return true
                }
            }
            if event.keyCode == 126 && !autocompleteSuggestions.isEmpty { // Up arrow
                highlightedSuggestionIndex = max(highlightedSuggestionIndex - 1, 0)
                return true
            }
            if event.keyCode == 51 && storage.searchText.isEmpty && hasActiveFilters {
                // Backspace on empty search removes last active filter chip.
                if pinboardFilterID != nil { pinboardFilterID = nil }
                else if sourceFilter != nil { sourceFilter = nil }
                else if storage.selectedTypeFilter != nil { storage.selectedTypeFilter = nil }
                else if dateFilter != nil { dateFilter = nil }
                return true
            }
            return false
        }

        if command && chars == "c" { QuickPasteManager.shared.copy(items: selectedItems); return true }
        if command && chars == "a" { selectedIDs = Set(visibleItems.map(\.id)); return true }
        if command && chars == "z" { undoDelete(); return true }
        if command && chars == "e", let item = focusedItem { ItemInspector.shared.show(item: item, editing: true); return true }
        if command && chars == "r", let item = focusedItem { ItemInspector.shared.show(item: item, editing: true, focusTitle: true); return true }
        if command && chars == "o", let item = focusedItem { openItem(item); return true }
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
        if !command && !event.modifierFlags.contains(.control) && !chars.isEmpty &&
            chars.unicodeScalars.allSatisfy({ !$0.properties.isWhitespace && $0.value >= 32 && $0.value < 0xF700 }) {
            storage.searchText += event.characters ?? chars
            openSearch()
            return true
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
        for item in deletedItems.reversed() { storage.addItem(item) }
        deletedItems = []
        resetSelection()
    }

    private func confirmClearHistory() {
        let alert = NSAlert()
        alert.messageText = "Clear unpinned clipboard history?"
        alert.informativeText = "Pinned clips will be kept. You can undo this while Pastey stays open."
        alert.addButton(withTitle: "Clear History")
        alert.addButton(withTitle: "Cancel")
        PasteyWindowController.shared.isPresentingAuxiliaryWindow = true
        if alert.runModal() == .alertFirstButtonReturn {
            deletedItems = storage.items.filter { $0.pinboardId == nil }
            storage.clearHistory()
        }
        PasteyWindowController.shared.isPresentingAuxiliaryWindow = false
    }

    private func createTextClip() {
        let boardID = storage.activePinboardId == "clipboard" ? nil : storage.activePinboardId
        ItemInspector.shared.showNewTextClip(pinboardID: boardID)
    }

    private func symbolForType(_ type: ItemType) -> String {
        switch type {
        case .text: return "doc.plaintext"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .color: return "paintpalette"
        case .link: return "link"
        case .image: return "photo"
        case .file: return "doc"
        }
    }

    // MARK: - Drag & Drop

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
        guard board != "clipboard", !isSearching, let provider = providers.first,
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
        }
        return true
    }
}

// MARK: - Paste-Parity Clip Card

private struct ClipCard: View {
    let item: PasteyItem
    let selected: Bool
    let index: Int
    let pinboardColor: Color?

    @Environment(\.colorScheme) private var scheme
    @ViewState private var hovered = false
    @ObservedObject private var links = LinkPreviewStore.shared

    private var cardBackground: Color {
        scheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.12) : .white
    }

    private var headerColor: Color {
        if let pinboardColor { return pinboardColor }
        return VisualCache.shared.brandColor(forBundleID: item.sourceBundleId, fallbackType: item.rawType)
    }

    private var showAppTile: Bool {
        pinboardColor == nil
    }

    var body: some View {
        Group {
            if item.rawType == .color {
                fullBleedColorCard
            } else {
                standardCard
            }
        }
        .frame(width: 248, height: 236)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    selected ? Color.accentColor : Color.primary.opacity(hovered ? 0.16 : 0.06),
                    lineWidth: selected ? 2.75 : 0.75
                )
        )
        .shadow(color: .black.opacity(selected ? 0.22 : 0.10), radius: selected ? 10 : 4, y: selected ? 4 : 2)
        .scaleEffect(hovered && !selected ? 1.008 : 1.0)
        .animation(.easeOut(duration: 0.12), value: hovered)
        .animation(.easeOut(duration: 0.12), value: selected)
        .onHover { hovered = $0 }
        .onAppear { if item.rawType == .link { links.request(item.content) } }
        .onReceive(NotificationCenter.default.publisher(for: .init("pastey.linkPreviewsChanged"))) { _ in
            if item.rawType == .link { links.request(item.content) }
        }
    }

    private var fullBleedColorCard: some View {
        let hex = item.colorHex ?? item.content
        let swatchColor = Color(hex: hex) ?? .gray
        let isLight = VisualCache.isLightColor(hex: hex)
        let fg: Color = isLight ? .black.opacity(0.82) : .white

        return ZStack {
            swatchColor
            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title ?? "Color")
                            .font(.system(size: 13, weight: .semibold))
                        Text(item.relativeTime)
                            .font(.system(size: 10.5))
                            .opacity(0.75)
                    }
                    .foregroundStyle(fg)
                    .padding(.leading, 13)
                    .padding(.top, 10)
                    Spacer()
                    if showAppTile {
                        appIconTile
                    }
                }
                Spacer()
                Text(hex.uppercased())
                    .font(.system(size: 18, weight: .semibold, design: .monospaced))
                    .foregroundStyle(fg)
                Spacer()
                if hovered && index < 9 {
                    Text("⌘\(index + 1)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(fg.opacity(0.75))
                        .padding(.bottom, 8)
                } else {
                    Spacer().frame(height: 22)
                }
            }
        }
    }

    private var standardCard: some View {
        VStack(spacing: 0) {
            // Vivid header bar
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title ?? item.rawType.displayName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    if pinboardColor == nil || item.title == nil {
                        Text(item.relativeTime)
                            .font(.system(size: 10.5))
                            .opacity(0.80)
                    }
                }
                .padding(.leading, 13)
                .padding(.trailing, 8)
                Spacer(minLength: 0)
                if showAppTile {
                    appIconTile
                }
            }
            .foregroundStyle(.white)
            .frame(height: 46)
            .background(headerColor)

            // Card content body
            cardBody
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(cardBackground)
        }
    }

    @ViewBuilder
    private var appIconTile: some View {
        if let icon = VisualCache.shared.appIcon(forBundleID: item.sourceBundleId) {
            ZStack {
                Color.white
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .padding(4)
            }
            .frame(width: 46, height: 46)
        } else {
            ZStack {
                Color.white.opacity(0.18)
                Image(systemName: typeSymbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(width: 46, height: 46)
        }
    }

    @ViewBuilder
    private var cardBody: some View {
        switch item.rawType {
        case .image:
            ZStack(alignment: .bottom) {
                if let data = item.imageData, let image = VisualCache.shared.thumbnail(forChecksum: item.checksum, data: data) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 248, height: 190)
                        .clipped()
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                if let dims = item.imageDimensions {
                    Text(dims)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.48), in: Capsule())
                        .padding(.bottom, 8)
                }
            }

        case .link:
            VStack(spacing: 0) {
                // Top ~65% preview visual
                Group {
                    if let image = links.previews[item.content]?.image {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 248, height: 122)
                            .clipped()
                    } else {
                        ZStack {
                            Color.primary.opacity(scheme == .dark ? 0.06 : 0.04)
                            Image(systemName: "globe")
                                .font(.system(size: 32, weight: .ultraLight))
                                .foregroundStyle(.secondary.opacity(0.75))
                        }
                        .frame(width: 248, height: 122)
                    }
                }

                // Bottom ~35% title + clean stripped URL
                VStack(alignment: .leading, spacing: 3) {
                    Text(links.previews[item.content]?.title ?? item.title ?? URL(string: item.content)?.host ?? "Link")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(VisualCache.displayURL(item.content))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
            }

        case .file:
            VStack(spacing: 0) {
                Spacer(minLength: 6)
                if let path = item.fileURLs?.first.flatMap({ URL(string: $0)?.path }) {
                    Image(nsImage: VisualCache.shared.fileIcon(forPath: path))
                        .resizable()
                        .scaledToFit()
                        .frame(width: 72, height: 72)
                } else {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                Text(item.content)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                cardCenteredFooter("\(item.fileURLs?.count ?? 1) file\((item.fileURLs?.count ?? 1) == 1 ? "" : "s")")
            }

        case .code:
            VStack(spacing: 0) {
                ZStack(alignment: .bottom) {
                    Text(VisualCache.shared.highlightedCode(item.content, checksum: item.checksum, isDark: scheme == .dark))
                        .font(.system(size: 11.5, design: .monospaced))
                        .lineSpacing(2.5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.horizontal, 13)
                        .padding(.top, 10)
                        .padding(.bottom, 4)

                    LinearGradient(
                        colors: [cardBackground.opacity(0), cardBackground],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 28)
                    .allowsHitTesting(false)
                }
                cardCenteredFooter("\(item.characterCount.formatted()) characters")
            }

        case .text, .color:
            VStack(spacing: 0) {
                ZStack(alignment: .bottom) {
                    Text(String(item.content.prefix(2000)))
                        .font(.system(size: 12.5))
                        .lineSpacing(2.5)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.horizontal, 13)
                        .padding(.top, 10)
                        .padding(.bottom, 4)

                    LinearGradient(
                        colors: [cardBackground.opacity(0), cardBackground],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 28)
                    .allowsHitTesting(false)
                }
                cardCenteredFooter("\(item.characterCount.formatted()) characters")
            }
        }
    }

    private func cardCenteredFooter(_ label: String) -> some View {
        ZStack {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack {
                if item.pinboardId != nil && pinboardColor == nil {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.secondary.opacity(0.8))
                }
                Spacer()
                if hovered && index < 9 {
                    Text("⌘\(index + 1)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 26)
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
        let view = NSView()
        context.coordinator.view = view
        let coordinator = context.coordinator
        coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak coordinator] event in
            guard let coordinator, event.window === coordinator.view?.window, event.window?.attachedSheet == nil else { return event }
            return coordinator.handler(event) ? nil : event
        }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { context.coordinator.handler = handler }
    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
        coordinator.monitor = nil
    }
}
