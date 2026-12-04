import AppKit
import UltraMacCore

/// The menu bar icon. Clicking it opens a menu.
@MainActor
final class StatusItemController: NSObject {
    private let statusItem: NSStatusItem
    private var visibility: NSKeyValueObservation?
    private var symbol = "sparkles"
    private var indicator: (color: NSColor, meaning: String)?

    /// - Parameter onVisibilityChange: called when the user drags the icon out
    ///   of the menu bar.
    init(menu: NSMenu, isVisible: Bool, onVisibilityChange: @escaping @MainActor (Bool) -> Void) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        statusItem.menu = menu
        statusItem.behavior = .removalAllowed
        statusItem.isVisible = isVisible
        visibility = statusItem.observe(\.isVisible, options: [.new]) { _, change in
            guard let visible = change.newValue else { return }
            DispatchQueue.main.async { onVisibilityChange(visible) }
        }
        render()
    }

    var isVisible: Bool {
        get { statusItem.isVisible }
        set { if statusItem.isVisible != newValue { statusItem.isVisible = newValue } }
    }

    /// A small status dot in the corner of the icon, or none. `meaning` is
    /// what VoiceOver and the tooltip say, so color is not the only signal.
    func setIndicator(_ color: NSColor?, meaning: String = "") {
        guard color != indicator?.color || meaning != (indicator?.meaning ?? "") else { return }
        indicator = color.map { ($0, meaning) }
        render()
    }

    private func render() {
        let description = indicator.map { "Ultra Mac, \($0.meaning)" } ?? "Ultra Mac"
        statusItem.button?.image = StatusIconImage.make(symbol: symbol, dot: indicator?.color, accessibility: description)
        statusItem.button?.toolTip = description
        statusItem.button?.setAccessibilityTitle(description)
    }
}
