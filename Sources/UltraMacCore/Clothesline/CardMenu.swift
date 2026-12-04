import AppKit

/// What a card's menu offers.
enum CardMenuItem: CaseIterable {
    case openInEditor
    case copy
    case copyText
    case style
    case showInFinder
    case archive
    case delete

    var title: String {
        switch self {
        case .openInEditor: "Open in Editor"
        case .copy: "Copy"
        case .copyText: "Copy Text"
        case .style: "Style…"
        case .showInFinder: "Show in Finder"
        case .archive: "Archive"
        case .delete: "Move to Trash"
        }
    }

    var symbol: String {
        switch self {
        case .openInEditor: "pencil.tip.crop.circle"
        case .copy: "doc.on.doc"
        case .copyText: "text.viewfinder"
        case .style: "paintpalette"
        case .showInFinder: "folder"
        case .archive: "archivebox"
        case .delete: "trash"
        }
    }
}

/// The standard menu that opens below a card when it is clicked.
@MainActor
enum CardMenu {
    static func popUp(below card: CGRect, perform: @escaping (CardMenuItem) -> Void) {
        let menu = NSMenu()
        for item in CardMenuItem.allCases {
            if item == .archive { menu.addItem(.separator()) }
            menu.addItem(ActionMenuItem(item.title, symbol: item.symbol) { perform(item) })
        }
        menu.popUp(positioning: nil, at: NSPoint(x: card.midX - menu.size.width / 2, y: card.minY - 4), in: nil)
    }
}
