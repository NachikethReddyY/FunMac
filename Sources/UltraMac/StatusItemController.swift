import AppKit
import UltraMacCore

@MainActor
final class StatusItemController: NSObject {
    private let statusItem: NSStatusItem
    private let onClick: (NSStatusBarButton) -> Void
    private var symbol = "sparkles"
    private var indicator: NSColor?

    init(onClick: @escaping (NSStatusBarButton) -> Void) {
        self.onClick = onClick
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        statusItem.button?.target = self
        statusItem.button?.action = #selector(clicked)
        render()
    }

    func setIcon(symbol: String) {
        self.symbol = symbol
        render()
    }

    /// A small status dot in the corner of the icon, or none when `color` is nil.
    /// Used for the Hyper Key state: green active, orange needs permission.
    func setIndicator(_ color: NSColor?) {
        indicator = color
        render()
    }

    @objc private func clicked() {
        guard let button = statusItem.button else { return }
        onClick(button)
    }

    private func render() {
        statusItem.button?.image = StatusIconImage.make(symbol: symbol, dot: indicator)
    }
}
