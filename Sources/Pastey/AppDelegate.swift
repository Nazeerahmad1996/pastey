import AppKit

public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        PasteyWindowController.shared.setup()
        setupStatusItem()
        PasteboardMonitor.shared.startMonitoring()
        OCRIndexer.shared.start()
        HotkeyManager.shared.registerGlobalShortcut()
        // Retention also runs while the clipboard is idle.
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in StorageManager.shared.applyRetention() }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.pastey.show"), object: nil, queue: .main) { _ in PasteyWindowController.shared.show() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { PasteyWindowController.shared.show() }
    }
    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { PasteyWindowController.shared.show(); return true }
    public func applicationWillTerminate(_ notification: Notification) { PasteboardMonitor.shared.stopMonitoring(); HotkeyManager.shared.unregister() }
    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let symbol = NSImage(systemSymbolName: "square.stack.3d.up.fill", accessibilityDescription: "Pastey Clipboard")
        symbol?.isTemplate = true
        item.button?.image = symbol
        item.button?.target = self; item.button?.action = #selector(statusClicked(_:)); item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        let menu = NSMenu()
        for (title, action, key) in [("Open Clipboard", #selector(toggleShelf), ""), ("Settings…", #selector(openSettings), ","), ("Pause / Resume Capture", #selector(toggleCapture), ""), ("Quit Pastey", #selector(quitApp), "q")] {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: key); entry.target = self; menu.addItem(entry)
        }
        statusItem = item; statusMenu = menu
        let appMenu = NSMenu(); let appRoot = NSMenuItem(); let submenu = NSMenu()
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ","); settings.target = self; submenu.addItem(settings)
        let quit = NSMenuItem(title: "Quit Pastey", action: #selector(quitApp), keyEquivalent: "q"); quit.target = self; submenu.addItem(quit)
        appRoot.submenu = submenu; appMenu.addItem(appRoot); NSApp.mainMenu = appMenu
    }
    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp, let statusMenu {
            statusItem?.menu = statusMenu; sender.performClick(nil); statusItem?.menu = nil
        } else { PasteyWindowController.shared.toggle() }
    }
    @objc private func toggleShelf() { PasteyWindowController.shared.toggle() }
    @objc private func toggleCapture() { PasteboardMonitor.shared.isPaused.toggle() }
    @objc private func openSettings() { SettingsWindow.shared.show() }
    @objc private func quitApp() { NSApp.terminate(nil) }
}
