import AppKit
import UltraMacCore
import SwiftUI

/// Owns the expanded Ultra Mac window. While it is open the app shows a Dock
/// icon (regular activation policy); closing it returns to menu-bar-only.
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private let model: LauncherModel
    private var window: NSWindow?

    init(model: LauncherModel) {
        self.model = model
        super.init()
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        // The sidebar runs to the top edge, under a transparent title bar.
        // The traffic lights sit over it; the title itself is hidden.
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "Ultra Mac"
        window.minSize = NSSize(width: 640, height: 420)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ExpandedView(model: model))
        window.center()
        window.delegate = self
        return window
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
