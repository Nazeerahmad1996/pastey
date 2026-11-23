import AppKit
import SwiftUI

public final class PasteyPanel: NSPanel {
    public init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        animationBehavior = .none
    }
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }
    public override func cancelOperation(_ sender: Any?) { PasteyWindowController.shared.hide() }
}

public final class PasteyWindowController: NSObject, NSWindowDelegate {
    public static let shared = PasteyWindowController()
    private var panel: PasteyPanel?
    public var isPresentingAuxiliaryWindow = false
    public private(set) var previousApplication: NSRunningApplication?
    public var isVisible: Bool { panel?.isVisible ?? false }

    public func setup() {
        guard panel == nil else { return }
        let rect = calculateFrame()
        let p = PasteyPanel(contentRect: rect)
        p.title = "Pastey Clipboard"
        p.delegate = self
        let hosting = NSHostingView(rootView: PasteyShelfView().environmentObject(StorageManager.shared))
        hosting.autoresizingMask = [.width, .height]
        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: rect.size))
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 22
        effect.layer?.masksToBounds = true
        hosting.frame = effect.bounds
        effect.addSubview(hosting)
        p.contentView = effect
        panel = p
    }
    public func toggle() { isVisible ? hide() : show() }
    public func show() {
        setup()
        guard let p = panel else { return }
        if !p.isVisible { capturePreviousApplication() }
        let appearance = UserDefaults.standard.string(forKey: "pastey.appearance") ?? "system"
        p.appearance = appearance == "system" ? nil : NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
        p.setFrame(calculateFrame(), display: true)
        p.alphaValue = 1
        p.makeKeyAndOrderFront(nil)
        NotificationCenter.default.post(name: .pasteyShelfShown, object: nil)
    }
    public func capturePreviousApplication() {
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier { previousApplication = front }
    }
    public func hide() { panel?.orderOut(nil) }
    public func windowDidResignKey(_ notification: Notification) {
        guard NSApp.modalWindow == nil, panel?.attachedSheet == nil else { return }
        hide()
    }
    private func calculateFrame() -> NSRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
        let frame = screen.visibleFrame
        let height = min(max(UserDefaults.standard.double(forKey: "pastey.shelfHeight"), 332), 480)
        return NSRect(x: frame.minX + 8, y: frame.minY + 4, width: frame.width - 16, height: height)
    }
}

extension Notification.Name {
    static let pasteyShelfShown = Notification.Name("pastey.shelf.shown")
}
