import AppKit
import SwiftUI
import ServiceManagement

public final class SettingsWindow: NSObject, NSWindowDelegate {
    public static let shared = SettingsWindow()
    private var window: NSWindow?
    public func show() {
        PasteyWindowController.shared.capturePreviousApplication()
        PasteyWindowController.shared.hide()
        PasteyWindowController.shared.isPresentingAuxiliaryWindow = true
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 590), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Pastey Settings"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: PasteySettingsView())
            window.delegate = self
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
    public func windowWillClose(_ notification: Notification) { PasteyWindowController.shared.isPresentingAuxiliaryWindow = false }
}

private struct PasteySettingsView: View {
    @AppStorage("pastey.capturePaused") private var paused = false
    @AppStorage("pastey.copyOnly") private var copyOnly = false
    @AppStorage("pastey.plainText") private var plainText = false
    @AppStorage("pastey.linkPreviews") private var linkPreviews = false
    @AppStorage("pastey.excludedBundleIDs") private var excluded = ""
    @AppStorage("pastey.appearance") private var appearance = "system"
    @AppStorage("pastey.shortcut") private var shortcut = "shiftCommand"
    @AppStorage("pastey.shelfHeight") private var shelfHeight = 316.0
    @ObservedObject private var hotkey = HotkeyManager.shared
    @ViewState private var retention = UserDefaults.standard.integer(forKey: PasteyPreferences.retentionDays)
    @ViewState private var capacity = UserDefaults.standard.integer(forKey: PasteyPreferences.historyLimit)
    @ViewState private var loginEnabled = SMAppService.mainApp.status == .enabled
    @ViewState private var loginError: String?
    @ViewState private var trusted = AXIsProcessTrusted()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Pastey").font(.system(size: 24, weight: .semibold))
                    Text("Your clipboard, on this Mac.").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Text("LOCAL ONLY").font(.system(size: 9, weight: .bold)).tracking(1.2).padding(7).background(.green.opacity(0.12), in: Capsule()).foregroundStyle(.green)
            }
            TabView {
                general.tabItem { Label("General", systemImage: "slider.horizontal.3") }
                privacy.tabItem { Label("Privacy & History", systemImage: "hand.raised") }
                shortcuts.tabItem { Label("Shortcuts", systemImage: "keyboard") }
            }
            if let error = loginError { Text(error).font(.caption).foregroundStyle(.red) }
            Text("History is stored in Application Support/Pastey on this Mac. No account or cloud sync. Website previews are optional and off by default.").font(.caption).foregroundStyle(.secondary)
        }.padding(24).frame(width: 540, height: 590)
    }
    private var general: some View {
        Form {
            Toggle("Pause clipboard capture", isOn: $paused)
            Toggle("Copy to clipboard instead of direct paste", isOn: $copyOnly)
            Toggle("Always paste as plain text", isOn: $plainText)
            Toggle("Fetch website titles and preview images", isOn: $linkPreviews).onChange(of: linkPreviews) { _ in LinkPreviewStore.shared.reset() }
            Text("When enabled, Pastey visits copied URLs to load previews. Leave off to keep Pastey offline.").font(.caption).foregroundStyle(.secondary)
            Picker("Shelf appearance", selection: $appearance) {
                Text("System").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark")
            }
            Picker("Open clipboard", selection: $shortcut) {
                Text("⇧⌘V").tag("shiftCommand"); Text("⌥⌘V").tag("optionCommand"); Text("⌃⌥V").tag("controlOption")
            }.onChange(of: shortcut) { _ in HotkeyManager.shared.registerGlobalShortcut() }
            if let warning = hotkey.shortcutWarning { Text(warning).font(.caption).foregroundStyle(.orange) }
            HStack { Text("Shelf height"); Slider(value: $shelfHeight, in: 316...460, step: 10) }
            Toggle("Launch at login", isOn: $loginEnabled).onChange(of: loginEnabled) { enabled in
                do { if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; loginError = nil }
                catch { loginError = error.localizedDescription; loginEnabled = SMAppService.mainApp.status == .enabled }
            }
            Divider()
            HStack {
                Label(trusted ? "Direct paste is available" : "Accessibility is needed for direct paste", systemImage: trusted ? "checkmark.circle" : "keyboard")
                    .font(.caption)
                Spacer()
                Button(trusted ? "Recheck" : "Enable…") {
                    trusted = AXIsProcessTrusted()
                    if !trusted {
                        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                        trusted = AXIsProcessTrustedWithOptions(options)
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                }
            }
            Text("Without Accessibility, Pastey copies the selected clip and you press ⌘V yourself.").font(.caption).foregroundStyle(.secondary)
        }.padding(18)
    }
    private var privacy: some View {
        Form {
            Picker("Keep unpinned history", selection: $retention) {
                Text("Forever").tag(0); Text("1 day").tag(1); Text("1 week").tag(7); Text("1 month").tag(30); Text("1 year").tag(365)
            }
            Picker("Maximum unpinned items", selection: $capacity) {
                Text("Unlimited").tag(0); Text("250").tag(250); Text("1,000").tag(1000); Text("5,000").tag(5000)
            }
            Button("Apply History Limits…") {
                let alert = NSAlert(); alert.messageText = "Apply these history limits?"
                alert.informativeText = "Unpinned clips outside these limits will be removed. Pinned clips are kept."
                alert.addButton(withTitle: "Apply"); alert.addButton(withTitle: "Cancel")
                if alert.runModal() == .alertFirstButtonReturn {
                    UserDefaults.standard.set(retention, forKey: PasteyPreferences.retentionDays)
                    UserDefaults.standard.set(capacity, forKey: PasteyPreferences.historyLimit)
                    StorageManager.shared.applyRetention()
                }
            }
            Divider()
            Text("Ignore these apps (one bundle identifier per line)").font(.caption)
            TextEditor(text: $excluded).font(.system(size: 12, design: .monospaced)).frame(height: 105)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(.secondary.opacity(0.2)))
            Text("Example: com.apple.Terminal\nPassword managers and concealed, transient, or generated clipboard content are ignored automatically.").font(.caption).foregroundStyle(.secondary)
            Button("Show Local Data Folder") { NSWorkspace.shared.activateFileViewerSelecting([StorageManager.shared.fileURL]) }
        }.padding(18)
    }
    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: 10) {
            shortcutRow("Open clipboard", hotkey.displayShortcut)
            shortcutRow("Select clips", "← / →")
            shortcutRow("Paste / paste plain text", "↵ / ⇧↵")
            shortcutRow("Quick paste first nine clips", "⌘1 … ⌘9")
            shortcutRow("Power search & filters", "⌘F or start typing")
            shortcutRow("Switch between search and results", "Tab / ↓")
            shortcutRow("Show search match in Clipboard timeline", "⌘G")
            shortcutRow("Preview / edit / rename clip", "Space / ⌘E / ⌘R")
            shortcutRow("Open link or reveal file", "⌘O")
            shortcutRow("New text clip / new pinboard", "⌘N / ⇧⌘N")
            shortcutRow("Copy / select all / delete / undo", "⌘C / ⌘A / ⌫ / ⌘Z")
            shortcutRow("Close clipboard or clear search", "Esc")
            Text("⌘-click or ⇧-click to select multiple clips. Drag clips onto a pinboard to pin them. Right-click cards and pinboards for more actions.").font(.caption).foregroundStyle(.secondary).padding(.top, 4)
            Spacer()
        }.padding(18)
    }
    private func shortcutRow(_ label: String, _ keys: String) -> some View {
        HStack { Text(label); Spacer(); Text(keys).foregroundStyle(.secondary).font(.system(size: 11, design: .monospaced)) }.font(.system(size: 12))
    }
}
