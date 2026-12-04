import AppKit
import SwiftUI

/// A panel that can take keyboard focus, so the search field works.
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Shows the clipboard popup as a floating panel in the middle of the screen the
/// pointer is on, and sends it the keyboard commands.
@MainActor
final class ClipboardPopupController: NSObject, NSWindowDelegate {
    static let frameName = "UltraMacClipboard"
    static let defaultSize = NSSize(width: 720, height: 460)
    static let minimumSize = NSSize(width: 560, height: 360)

    private var panel: KeyablePanel?
    private var keyMonitor: Any?

    func show(store: ClipboardStore, paster: ClipboardPaster) {
        close()
        let panel = self.panel ?? makePanel()
        self.panel = panel

        let model = ClipboardPanelModel(
            store: store,
            paste: { [weak self] item, asPlainText in
                self?.closeAndReturnFocus()
                Task { @MainActor in
                    // The previous app needs the focus back before Cmd+V.
                    try? await Task.sleep(for: .milliseconds(150))
                    _ = paster.paste(item, asPlainText: asPlainText)
                }
            },
            copy: { [weak self] item in
                paster.write(item)
                self?.closeAndReturnFocus()
            },
            close: { [weak self] in self?.close() }
        )

        // The system's blurred window material; it turns solid by itself under
        // Reduce Transparency.
        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: panel.frame.size))
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        let hosting = NSHostingView(rootView: ClipboardPopupView(model: model))
        hosting.sizingOptions = []
        hosting.frame = background.bounds
        hosting.autoresizingMask = [.width, .height]
        background.addSubview(hosting)
        panel.contentView = background

        centre(panel)
        installKeyMonitor(for: panel, model: model)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    func windowWillClose(_ notification: Notification) {
        close()
    }

    private func closeAndReturnFocus() {
        close()
        NSApp.deactivate()
    }

    /// Made once, so the size the user chose is restored and saved by AppKit.
    private func makePanel() -> KeyablePanel {
        let panel = KeyablePanel(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.titled, .fullSizeContentView, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Clipboard History"
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = true
        panel.minSize = Self.minimumSize
        panel.delegate = self
        panel.setFrameAutosaveName(Self.frameName)
        return panel
    }

    private func centre(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else {
            panel.center()
            return
        }
        let visible = screen.visibleFrame
        let size = NSSize(
            width: min(max(panel.frame.width, Self.minimumSize.width), visible.width),
            height: min(max(panel.frame.height, Self.minimumSize.height), visible.height)
        )
        panel.setFrame(
            NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                   width: size.width, height: size.height),
            display: false
        )
    }

    /// Sees keys before the search field and the menus do.
    private func installKeyMonitor(for panel: NSPanel, model: ClipboardPanelModel) {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak panel] event in
            // Local monitors run on the main thread. `NSEvent` is not Sendable,
            // so only the answer crosses the isolation check.
            nonisolated(unsafe) let pressed = event
            let used = MainActor.assumeIsolated {
                guard let panel, pressed.window === panel else { return false }
                return Self.handle(pressed, in: panel, model: model)
            }
            return used ? nil : event
        }
    }

    /// True when the key was used up.
    private static func handle(_ event: NSEvent, in panel: NSPanel, model: ClipboardPanelModel) -> Bool {
        let editor = panel.firstResponder as? NSTextView
        // Leave keys to an input method while it is composing.
        if editor?.hasMarkedText() == true { return false }

        guard let command = ClipboardKeyCommand(
            keyCode: event.keyCode,
            characters: event.charactersIgnoringModifiers,
            modifiers: event.modifierFlags
        ) else {
            // Typing goes to the search field, wherever the focus wandered.
            if event.modifierFlags.isDisjoint(with: [.command, .control]), editor?.isFieldEditor != true {
                let field = panel.contentView.flatMap { searchField(in: $0) }
                field?.takeCursor(selectingAll: false)
            }
            return false
        }
        // Command+C copies selected text, if any is selected.
        if command == .copy, let editor, editor.selectedRange().length > 0 { return false }
        model.perform(command)
        return true
    }

    private static func searchField(in view: NSView) -> ClipboardSearchField.Field? {
        if let field = view as? ClipboardSearchField.Field { return field }
        return view.subviews.lazy.compactMap { searchField(in: $0) }.first
    }
}
