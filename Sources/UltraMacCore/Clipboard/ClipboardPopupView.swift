import SwiftUI

/// The searchable history list. Keyboard: arrows move, Return pastes,
/// Command+Delete removes, Escape closes. Pin and delete are also in the
/// row's context menu.
struct ClipboardPopupView: View {
    let store: ClipboardStore
    let paste: (ClipboardItem) -> Void
    let close: () -> Void

    @State private var query = ""
    @State private var items: [ClipboardItem] = []
    @State private var selection = ClipboardSelection(count: 0)
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 8) {
            TextField("Search Clipboard", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)
                .onSubmit(pasteSelected)
                .onChange(of: query) { reload(resetSelection: true) }

            if items.isEmpty {
                Group {
                    if query.isEmpty {
                        ContentUnavailableView("Nothing Copied Yet", systemImage: "doc.on.clipboard")
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { scroller in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                row(item, isSelected: index == selection.index)
                                    .onTapGesture {
                                        selection.select(index: index)
                                        pasteSelected()
                                    }
                                    .accessibilityAddTraits(index == selection.index ? [.isButton, .isSelected] : .isButton)
                                    .accessibilityAction {
                                        selection.select(index: index)
                                        pasteSelected()
                                    }
                            }
                        }
                    }
                    .onChange(of: selection.index) {
                        if items.indices.contains(selection.index) { scroller.scrollTo(items[selection.index].id) }
                    }
                }
            }

            Text("Return to paste · ⌘⌫ to delete · Esc to close")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(width: 360, height: 420)
        .onAppear {
            reload(resetSelection: true)
            searchFocused = true
        }
        .onKeyPress(.upArrow) {
            selection.moveUp()
            return .handled
        }
        .onKeyPress(.downArrow) {
            selection.moveDown()
            return .handled
        }
        .onKeyPress(.escape) {
            close()
            return .handled
        }
        .onKeyPress(.delete) {
            guard NSEvent.modifierFlags.contains(.command) else { return .ignored }
            deleteSelected()
            return .handled
        }
    }

    private func row(_ item: ClipboardItem, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon(for: item.kind))
                .frame(width: 16)
                .foregroundStyle(isSelected ? Color.white : Color.secondary)
                .accessibilityHidden(true)
            Text(preview(item))
                .lineLimit(2)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            if item.pinned {
                Image(systemName: "pin.fill")
                    .foregroundStyle(isSelected ? Color.white : Color.secondary)
                    .accessibilityLabel("Pinned")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .background(
            isSelected ? Color(nsColor: .selectedContentBackgroundColor) : Color.clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
        .contextMenu {
            Button("Paste") { paste(item) }
            Button(item.pinned ? "Unpin" : "Pin") { togglePin(item) }
            Button("Delete", role: .destructive) { delete(item) }
        }
    }

    private func reload(resetSelection: Bool) {
        items = (try? store.items(matching: query)) ?? []
        if resetSelection {
            selection = ClipboardSelection(count: items.count)
        } else {
            selection.clamp(toCount: items.count)
        }
    }

    private func pasteSelected() {
        guard items.indices.contains(selection.index) else { return }
        paste(items[selection.index])
    }

    private func deleteSelected() {
        guard items.indices.contains(selection.index) else { return }
        delete(items[selection.index])
    }

    private func delete(_ item: ClipboardItem) {
        try? store.delete(id: item.id)
        reload(resetSelection: false)
    }

    private func togglePin(_ item: ClipboardItem) {
        try? store.setPinned(id: item.id, !item.pinned)
        reload(resetSelection: false)
    }

    private func icon(for kind: ClipboardItemKind) -> String {
        switch kind {
        case .text: "text.alignleft"
        case .richText: "textformat"
        case .image: "photo"
        case .file: "doc"
        }
    }

    private func preview(_ item: ClipboardItem) -> String {
        switch item.payload {
        case .text(let text):
            return text
        case .richText(_, let plain):
            return plain
        case .image(_, let width, let height):
            return "Image \(width)×\(height)"
        case .files(let urls):
            return urls.map(\.lastPathComponent).joined(separator: ", ")
        }
    }
}
