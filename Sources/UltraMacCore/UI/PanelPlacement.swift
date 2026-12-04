import AppKit

extension NSPanel {
    /// Centres on the screen under the pointer, clamped to the minimum size
    /// and that screen's visible frame.
    func centreOnPointerScreen(minimumSize: NSSize) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else {
            center()
            return
        }
        let visible = screen.visibleFrame
        let size = NSSize(
            width: min(max(frame.width, minimumSize.width), visible.width),
            height: min(max(frame.height, minimumSize.height), visible.height)
        )
        setFrame(
            NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                   width: size.width, height: size.height),
            display: false
        )
    }
}
