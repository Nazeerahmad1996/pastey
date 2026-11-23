import AppKit
import Combine

/// A local queue consumed by ordinary Command-V key presses in other apps.
///
/// Advancing after a key press is best effort: macOS does not report whether a
/// receiving app actually pasted or when it finished reading the pasteboard.
/// Apps that read it late, or a paste with no editable field focused, can skip an
/// item. The shelf exposes Stop so the user can end the queue at any time.
public final class PasteStackManager: ObservableObject {
    public static let shared = PasteStackManager()

    @Published public private(set) var items: [PasteyItem] = []
    @Published public private(set) var isActive = false
    public var remainingCount: Int { items.count }

    private var keyMonitor: Any?
    private var advancement: DispatchWorkItem?
    private var sessionID = UUID()
    private var advanceID = UUID()
    private var isAdvancing = false
    private var preparedChangeCount = 0

    private init() {}

    public func start(items newItems: [PasteyItem]) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.start(items: newItems) }
            return
        }
        guard let first = newItems.first else {
            QuickPasteManager.shared.notice = "Select items to start a paste queue."
            return
        }
        guard AXIsProcessTrusted() else {
            stop()
            QuickPasteManager.shared.notice = "Enable Pastey in System Settings → Privacy & Security → Accessibility to use the paste queue."
            return
        }

        stop()
        let token = UUID()
        sessionID = token
        guard let monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            // Shift-Command-V remains the shelf shortcut. Only an unmodified
            // Command-V counts, and held-key autorepeat never consumes a queue.
            let modifiers = event.modifierFlags.intersection([.command, .shift, .control, .option])
            guard event.keyCode == 0x09, modifiers == .command, !event.isARepeat else { return }
            DispatchQueue.main.async { [weak self] in self?.scheduleAdvance(session: token) }
        }) else {
            QuickPasteManager.shared.notice = "Pastey couldn’t observe paste shortcuts. Check Accessibility access, then try the queue again."
            return
        }
        keyMonitor = monitor

        guard QuickPasteManager.shared.write(items: [first], plain: false) else {
            stop()
            return
        }
        preparedChangeCount = NSPasteboard.general.changeCount
        items = newItems
        isActive = true
        QuickPasteManager.shared.notice = "Paste queue ready. Each ⌘V pastes the next item; stop the queue from the shelf."
        PasteyWindowController.shared.hide()
    }

    /// Stops listening and drops the remaining queue without changing the clipboard.
    public func stop() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.stop() }
            return
        }
        sessionID = UUID()
        cancelAdvance()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        isActive = false
        items = []
    }

    /// Reverses only the remaining items and prepares the new first item.
    public func reverse() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.reverse() }
            return
        }
        guard isActive, !items.isEmpty else { return }
        cancelAdvance()
        items.reverse()
        if let first = items.first, !QuickPasteManager.shared.write(items: [first], plain: false) {
            stop()
        } else {
            preparedChangeCount = NSPasteboard.general.changeCount
        }
    }

    private func scheduleAdvance(session token: UUID) {
        guard isActive, sessionID == token, !isAdvancing else { return }
        // Two presses inside this interval can paste the same current item. We
        // intentionally avoid scheduling overlapping writes to the pasteboard.
        isAdvancing = true
        let operation = UUID()
        advanceID = operation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isActive, self.sessionID == token, self.advanceID == operation else { return }
            self.advancement = nil
            self.isAdvancing = false
            guard AXIsProcessTrusted() else {
                self.stop()
                QuickPasteManager.shared.notice = "The paste queue stopped because Accessibility access is no longer available."
                return
            }
            self.advance()
        }
        advancement = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func advance() {
        guard isActive, !items.isEmpty else { return }
        guard NSPasteboard.general.changeCount == preparedChangeCount else {
            stop()
            QuickPasteManager.shared.notice = "The clipboard changed, so the paste queue stopped. Your latest copy is still on the clipboard."
            return
        }
        items.removeFirst()
        guard let next = items.first else {
            // Leave the final pasted payload on the system clipboard.
            stop()
            QuickPasteManager.shared.notice = "Paste queue finished."
            return
        }
        if !QuickPasteManager.shared.write(items: [next], plain: false) { stop() }
        else { preparedChangeCount = NSPasteboard.general.changeCount }
    }

    private func cancelAdvance() {
        advanceID = UUID()
        advancement?.cancel()
        advancement = nil
        isAdvancing = false
    }

    deinit {
        advancement?.cancel()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }
}
