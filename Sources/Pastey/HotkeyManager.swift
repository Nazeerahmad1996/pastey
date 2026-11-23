import AppKit
import Carbon
import Combine

public final class HotkeyManager: ObservableObject {
    public static let shared = HotkeyManager()
    @Published public private(set) var displayShortcut = "⇧⌘V"
    @Published public private(set) var shortcutWarning: String?
    private var eventHandler: EventHandlerRef?
    private var hotKeyRef: EventHotKeyRef?

    public func registerGlobalShortcut() {
        unregister()
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { PasteyWindowController.shared.toggle() }
            return noErr
        }, 1, &eventType, nil, &eventHandler)
        let selected = UserDefaults.standard.string(forKey: "pastey.shortcut") ?? "shiftCommand"
        let options: [(String, UInt32, String)] = [
            ("shiftCommand", UInt32(cmdKey | shiftKey), "⇧⌘V"),
            ("optionCommand", UInt32(cmdKey | optionKey), "⌥⌘V"),
            ("controlOption", UInt32(controlKey | optionKey), "⌃⌥V")
        ]
        let ordered = options.filter { $0.0 == selected } + options.filter { $0.0 != selected }
        for (index, choice) in ordered.enumerated() {
            let id = EventHotKeyID(signature: OSType(0x50535459), id: 1)
            if RegisterEventHotKey(UInt32(kVK_ANSI_V), choice.1, id, GetApplicationEventTarget(), 0, &hotKeyRef) == noErr {
                displayShortcut = choice.2
                shortcutWarning = index == 0 ? nil : "Your chosen shortcut is in use. Pastey is using \(choice.2)."
                return
            }
        }
        shortcutWarning = "All configured shortcuts are in use. Open Pastey from the menu bar."
    }
    public func unregister() {
        if let ref = hotKeyRef { UnregisterEventHotKey(ref) }; hotKeyRef = nil
        if let handler = eventHandler { RemoveEventHandler(handler) }; eventHandler = nil
    }
}
