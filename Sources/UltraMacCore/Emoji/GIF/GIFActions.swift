import AppKit
import SwiftUI

enum GIFAction: CaseIterable, Hashable {
    case paste, copyGIF, copyLink

    var title: String {
        switch self {
        case .paste: "Paste"
        case .copyGIF: "Copy GIF"
        case .copyLink: "Copy GIF Link"
        }
    }

    var keyEquivalent: String {
        switch self {
        case .paste: "\r"
        case .copyGIF, .copyLink: "c"
        }
    }

    var modifiers: NSEvent.ModifierFlags {
        switch self {
        case .paste: []
        case .copyGIF: .command
        case .copyLink: [.command, .shift]
        }
    }
}

@MainActor
private final class GIFMenuTarget: NSObject {
    let model: GIFPanelModel
    let item: GIFItem

    init(model: GIFPanelModel, item: GIFItem) { self.model = model; self.item = item }

    @objc func performAction(_ sender: NSMenuItem) {
        guard GIFAction.allCases.indices.contains(sender.tag) else { return }
        model.perform(GIFAction.allCases[sender.tag], on: item)
    }
}

@MainActor
func gifActionsMenu(for item: GIFItem, model: GIFPanelModel) -> NSMenu {
    let menu = NSMenu(title: "GIF Actions")
    let target = GIFMenuTarget(model: model, item: item)
    for (index, action) in GIFAction.allCases.enumerated() {
        let entry = NSMenuItem(title: action.title, action: #selector(GIFMenuTarget.performAction(_:)), keyEquivalent: action.keyEquivalent)
        entry.target = target
        entry.tag = index
        entry.keyEquivalentModifierMask = action.modifiers
        menu.addItem(entry)
    }
    // NSMenu does not retain targets strongly.
    objc_setAssociatedObject(menu, "gif.menu.target", target, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    return menu
}

struct GIFContextMenu: View {
    let item: GIFItem
    let model: GIFPanelModel

    var body: some View {
        ForEach(GIFAction.allCases, id: \.self) { action in
            if let key = action.keyEquivalent.first {
                Button(action.title) { model.perform(action, on: item) }
                    .keyboardShortcut(KeyEquivalent(key), modifiers: action.modifiers.swiftUIFlags)
            }
        }
    }
}
