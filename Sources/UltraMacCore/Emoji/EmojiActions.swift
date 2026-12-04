import AppKit
import SwiftUI

enum EmojiAction: CaseIterable, Hashable {
    case paste, copy, copyName, suggest, removeFromFrequent

    var title: String {
        switch self {
        case .paste: "Paste"
        case .copy: "Copy"
        case .copyName: "Copy Name"
        case .suggest: "Suggest with Apple Intelligence"
        case .removeFromFrequent: "Remove from Frequently Used"
        }
    }

    var keyEquivalent: String {
        switch self {
        case .paste: "\r"
        case .copy, .copyName: "c"
        case .suggest: "i"
        case .removeFromFrequent: ""
        }
    }

    var modifiers: NSEvent.ModifierFlags {
        switch self {
        case .paste, .removeFromFrequent: []
        case .copy, .suggest: .command
        case .copyName: [.command, .shift]
        }
    }
}

@MainActor
private final class EmojiMenuTarget: NSObject {
    let model: EmojiPanelModel
    let record: EmojiRecord

    init(model: EmojiPanelModel, record: EmojiRecord) { self.model = model; self.record = record }

    @objc func performAction(_ sender: NSMenuItem) {
        guard EmojiAction.allCases.indices.contains(sender.tag) else { return }
        model.perform(EmojiAction.allCases[sender.tag], on: record)
    }
}

@MainActor
func emojiActionsMenu(for record: EmojiRecord, model: EmojiPanelModel) -> NSMenu {
    let menu = NSMenu(title: "Emoji Actions")
    let target = EmojiMenuTarget(model: model, record: record)
    for (index, action) in EmojiAction.allCases.enumerated() {
        let item = NSMenuItem(title: action.title, action: #selector(EmojiMenuTarget.performAction(_:)), keyEquivalent: action.keyEquivalent)
        item.target = target
        item.tag = index
        item.keyEquivalentModifierMask = action.modifiers
        menu.addItem(item)
    }
    // NSMenu does not retain targets strongly.
    objc_setAssociatedObject(menu, "emoji.menu.target", target, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    return menu
}

struct EmojiContextMenu: View {
    let record: EmojiRecord
    let model: EmojiPanelModel

    var body: some View {
        ForEach(EmojiAction.allCases, id: \.self) { action in
            if let key = action.keyEquivalent.first {
                Button(action.title) { model.perform(action, on: record) }
                    .keyboardShortcut(KeyEquivalent(key), modifiers: action.modifiers.swiftUIFlags)
            } else {
                Button(action.title) { model.perform(action, on: record) }
            }
        }
    }
}

private extension NSEvent.ModifierFlags {
    var swiftUIFlags: SwiftUI.EventModifiers {
        var result: SwiftUI.EventModifiers = []
        if contains(.command) { result.insert(.command) }
        if contains(.shift) { result.insert(.shift) }
        if contains(.option) { result.insert(.option) }
        if contains(.control) { result.insert(.control) }
        return result
    }
}
