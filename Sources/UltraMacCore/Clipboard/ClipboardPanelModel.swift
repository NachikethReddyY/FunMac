import Foundation
import Observation

/// What the popup shows and every command on it. The views and the keyboard both
/// go through here.
@MainActor
@Observable
final class ClipboardPanelModel {
    var query = "" {
        didSet { if query != oldValue { reload(resetSelection: true) } }
    }

    var filter = ClipboardFilter.all {
        didSet { if filter != oldValue { reload(resetSelection: true) } }
    }

    private(set) var sections: [(title: String?, items: [ClipboardItem])] = []
    /// The rows in the order shown.
    private(set) var items: [ClipboardItem] = []
    private(set) var selection = ClipboardSelection(count: 0)
    /// Changes when the list should scroll back to the top.
    private(set) var resetCount = 0

    let imageStore: ClipboardImageStore

    @ObservationIgnored private let store: ClipboardStore
    @ObservationIgnored private let onPaste: (ClipboardItem, _ asPlainText: Bool) -> Void
    @ObservationIgnored private let onCopy: (ClipboardItem) -> Void
    @ObservationIgnored private let onClose: () -> Void
    @ObservationIgnored private let confirmClear: () -> Bool
    /// Puts the cursor in the search field; set by the field itself.
    @ObservationIgnored var focusSearch: () -> Void = {}

    init(
        store: ClipboardStore,
        paste: @escaping (ClipboardItem, Bool) -> Void,
        copy: @escaping (ClipboardItem) -> Void,
        close: @escaping () -> Void,
        confirmClear: @escaping () -> Bool = {
            Confirm.destructive(
                "Clear clipboard history?", "Pinned items are kept. You can’t undo this.",
                action: "Clear History"
            )
        }
    ) {
        self.store = store
        imageStore = store.images
        onPaste = paste
        onCopy = copy
        onClose = close
        self.confirmClear = confirmClear
        reload(resetSelection: true)
    }

    var selectedItem: ClipboardItem? {
        items.indices.contains(selection.index) ? items[selection.index] : nil
    }

    /// False for an image whose file is gone: there is nothing to put back.
    func isAvailable(_ item: ClipboardItem) -> Bool {
        guard case .image(let fileName, _, _) = item.payload else { return true }
        return FileManager.default.fileExists(atPath: imageStore.url(forFileName: fileName).path)
    }

    func select(_ item: ClipboardItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        selection.select(index: index)
    }

    func paste(_ item: ClipboardItem, asPlainText: Bool = false) {
        guard isAvailable(item) else { return }
        onPaste(item, asPlainText)
    }

    func copy(_ item: ClipboardItem) {
        guard isAvailable(item) else { return }
        onCopy(item)
    }

    /// Pins or unpins. The highlight stays on the item that had it.
    func togglePin(_ item: ClipboardItem) {
        try? store.setPinned(id: item.id, !item.pinned)
        reload(keeping: selectedItem?.id)
    }

    /// Deletes one item. Deleting the highlighted row highlights the next one.
    func delete(_ item: ClipboardItem) {
        let selected = selectedItem?.id
        try? store.delete(id: item.id)
        reload(keeping: selected == item.id ? nil : selected)
    }

    func clearHistory() {
        defer { focusSearch() }
        guard confirmClear() else { return }
        try? store.clear()
        reload(resetSelection: true)
    }

    func perform(_ command: ClipboardKeyCommand) {
        switch command {
        case .moveUp: selection.moveUp()
        case .moveDown: selection.moveDown()
        case .paste: if let selectedItem { paste(selectedItem) }
        case .pastePlain: if let selectedItem { paste(selectedItem, asPlainText: true) }
        case .pasteRow(let digit):
            if let index = ClipboardFilter.quickIndex(forKeyEquivalent: digit, in: items) { paste(items[index]) }
        case .copy: if let selectedItem { copy(selectedItem) }
        case .togglePin: if let selectedItem { togglePin(selectedItem) }
        case .delete: if let selectedItem { delete(selectedItem) }
        case .focusSearch: focusSearch()
        case .cycleFilter(let backwards): filter = filter.cycled(backwards: backwards)
        case .escape:
            if query.isEmpty { onClose() } else { query = "" }
        }
    }

    private func reload(resetSelection: Bool) {
        guard load() else { return }
        if resetSelection {
            selection = ClipboardSelection(count: items.count)
            resetCount += 1
        } else {
            selection.clamp(toCount: items.count)
        }
    }

    /// Reloads and highlights `id` again. With nil, the highlight stays at the
    /// same position.
    private func reload(keeping id: UUID?) {
        reload(resetSelection: false)
        if let id, let index = items.firstIndex(where: { $0.id == id }) {
            selection.select(index: index)
        }
    }

    /// False when the store fails; the last list is then kept.
    private func load() -> Bool {
        guard let loaded = try? store.items(
            matching: query, kinds: filter.kinds, pinnedOnly: filter.pinnedOnly
        ) else { return false }
        sections = ClipboardFilter.sections(loaded, filter: filter)
        items = sections.flatMap(\.items)
        return true
    }
}
