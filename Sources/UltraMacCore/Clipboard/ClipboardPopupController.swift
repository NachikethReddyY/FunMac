import AppKit
import SwiftUI

/// A panel that can take keyboard focus, so the search field works.
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Shows the clipboard popup as a floating panel in the middle of the screen.
@MainActor
final class ClipboardPopupController {
    private var panel: NSPanel?

    func show(store: ClipboardStore, paster: ClipboardPaster) {
        close()
        let panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 420),
            styleMask: [.titled, .fullSizeContentView, .closable],
            backing: .buffered,
            defer: false
        )
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = true
        panel.contentView = NSHostingView(rootView: ClipboardPopupView(
            store: store,
            paste: { [weak self] item in self?.pasteAndClose(item, paster: paster) },
            close: { [weak self] in self?.close() }
        ))
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.panel = panel
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }

    /// Closes the popup and gives focus back to the previous app before
    /// pressing Cmd+V, so the paste lands in the right place.
    private func pasteAndClose(_ item: ClipboardItem, paster: ClipboardPaster) {
        close()
        NSApp.deactivate()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            _ = paster.paste(item)
        }
    }
}
