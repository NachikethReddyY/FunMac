import AppKit
import FunMacCore
import SwiftUI

/// Borderless panel that can take key focus, so it closes when it loses it.
private final class LauncherPanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

/// Owns the small launcher panel that hangs under the menu bar icon.
@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private static let size = CGSize(width: 320, height: 360)

    private let panel: LauncherPanel
    private let onExpand: () -> Void
    private var closedAt: Date?

    init(model: LauncherModel, onExpand: @escaping () -> Void) {
        self.onExpand = onExpand
        self.panel = LauncherPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        super.init()

        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }
        panel.contentView = NSHostingView(
            rootView: LauncherView(model: model) { [weak self] in self?.expand() }
        )
    }

    /// Opens the panel under `button`, or closes it if it is already open.
    func toggle(relativeTo button: NSStatusBarButton) {
        if panel.isVisible {
            close()
            return
        }
        // The click that dismissed the panel also resigns key on the way in;
        // ignore the status item action it triggers so the panel does not
        // immediately reopen.
        if let closedAt, Date().timeIntervalSince(closedAt) < 0.2 {
            return
        }
        show(relativeTo: button)
    }

    func close() {
        guard panel.isVisible else { return }
        closedAt = Date()
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    private func show(relativeTo button: NSStatusBarButton) {
        guard let window = button.window else { return }
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
        let origin = PanelPlacement.origin(anchor: anchor, size: Self.size, screen: screen)
        panel.setFrame(NSRect(origin: origin, size: Self.size), display: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func expand() {
        close()
        onExpand()
    }
}
