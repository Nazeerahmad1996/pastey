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
    private var isHiding = false
    public var isPresentingAuxiliaryWindow = false
    public private(set) var previousApplication: NSRunningApplication?
    public var previousApplicationName: String? { previousApplication?.localizedName }
    public var isVisible: Bool { (panel?.isVisible ?? false) && !isHiding }

    public func setup() {
        guard panel == nil else { return }
        let rect = calculateFrame()
        let p = PasteyPanel(contentRect: rect)
        p.title = "Pastey Clipboard"
        p.delegate = self
        let hosting = NSHostingView(rootView: PasteyShelfView().environmentObject(StorageManager.shared))
        hosting.autoresizingMask = [.width, .height]
        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: rect.size))
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 18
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
        isHiding = false
        if !p.isVisible { capturePreviousApplication() }
        let appearance = UserDefaults.standard.string(forKey: "pastey.appearance") ?? "system"
        p.appearance = appearance == "system" ? nil : NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)

        let targetFrame = calculateFrame()
        let startFrame = NSRect(x: targetFrame.origin.x, y: targetFrame.origin.y - 34, width: targetFrame.width, height: targetFrame.height)
        p.setFrame(startFrame, display: false)
        p.alphaValue = 0
        p.makeKeyAndOrderFront(nil)
        NotificationCenter.default.post(name: .pasteyShelfShown, object: nil)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.19
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
            p.animator().setFrame(targetFrame, display: true)
            p.animator().alphaValue = 1
        }
    }

    public func capturePreviousApplication() {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApplication = front
        }
    }

    public func hide() {
        guard let p = panel, p.isVisible, !isHiding else { return }
        isHiding = true
        let endFrame = NSRect(x: p.frame.origin.x, y: p.frame.origin.y - 28, width: p.frame.width, height: p.frame.height)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.13
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            p.animator().setFrame(endFrame, display: true)
            p.animator().alphaValue = 0
        }, completionHandler: { [weak self, weak p] in
            DispatchQueue.main.async {
                guard let self, self.isHiding else { return }
                p?.orderOut(nil)
                self.isHiding = false
            }
        })
    }

    public func windowDidResignKey(_ notification: Notification) {
        guard !isPresentingAuxiliaryWindow, NSApp.modalWindow == nil, panel?.attachedSheet == nil else { return }
        hide()
    }

    private func calculateFrame() -> NSRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
        let frame = screen.visibleFrame
        let height = min(max(UserDefaults.standard.double(forKey: "pastey.shelfHeight"), 316), 460)
        return NSRect(x: frame.minX + 6, y: frame.minY + 4, width: frame.width - 12, height: height)
    }
}

extension Notification.Name {
    static let pasteyShelfShown = Notification.Name("pastey.shelf.shown")
}
