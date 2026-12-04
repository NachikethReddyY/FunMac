import SwiftUI

/// The searchable history: a list on the left, the highlighted item on the
/// right. Keys are handled by the panel (`ClipboardKeyCommand`).
struct ClipboardPopupView: View {
    @Bindable var model: ClipboardPanelModel

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                PanelSearchField(
                    text: model.query,
                    placeholder: "Search Clipboard",
                    onChange: { model.query = $0 },
                    registerFocus: { model.focusSearch = $0 }
                )
                Picker("Show", selection: $model.filter) {
                    ForEach(ClipboardFilter.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }

            if let selected = model.selectedItem {
                GeometryReader { geometry in
                    HStack(spacing: 10) {
                        list
                            .frame(width: min(340, max(240, geometry.size.width * 0.42)))
                        Divider()
                        ClipboardPreviewView(item: selected, model: model)
                    }
                }
            } else {
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Text("↩ Paste   ⇧↩ Paste as Plain Text   ⌘P Pin   ⌘⌫ Delete   esc Close")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding([.horizontal, .bottom], 12)
        .padding(.top, 4)
        .frame(minWidth: 560, maxWidth: .infinity, minHeight: 320, maxHeight: .infinity)
    }

    @ViewBuilder
    private var emptyState: some View {
        if !model.query.isEmpty {
            ContentUnavailableView.search(text: model.query)
        } else {
            switch model.filter {
            case .all: ContentUnavailableView("Nothing Copied Yet", systemImage: "doc.on.clipboard")
            case .text: ContentUnavailableView("No Text", systemImage: "text.alignleft")
            case .images: ContentUnavailableView("No Images", systemImage: "photo")
            case .files: ContentUnavailableView("No Files", systemImage: "doc")
            case .pinned: ContentUnavailableView("No Pinned Items", systemImage: "pin")
            }
        }
    }

    private var list: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(rows) { row in
                        switch row.content {
                        case .heading(let title):
                            Text(title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.top, 4)
                                .accessibilityAddTraits(.isHeader)
                        case .item(let item, let index):
                            itemRow(item, index: index)
                        }
                    }
                }
            }
            .onChange(of: model.selectedItem?.id) { _, id in
                if let id { scroller.scrollTo(id.uuidString) }
            }
            .onChange(of: model.resetCount) {
                if let first = rows.first { scroller.scrollTo(first.id, anchor: .top) }
            }
        }
    }

    private func itemRow(_ item: ClipboardItem, index: Int) -> some View {
        let isSelected = index == model.selection.index
        return ClipboardRowView(
            item: item,
            imageStore: model.imageStore,
            isSelected: isSelected,
            quickNumber: index < 9 ? index + 1 : nil
        )
        .onTapGesture { model.select(item) }
        .simultaneousGesture(TapGesture(count: 2).onEnded { model.paste(item) })
        .contextMenu { ClipboardCommands(item: item, model: model) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.select(item) }
        .accessibilityAction(named: "Paste") { model.paste(item) }
    }

    /// Headings and items in one flat list, so the lazy stack only builds what
    /// is on screen.
    private var rows: [Row] {
        var result: [Row] = []
        var index = 0
        for section in model.sections {
            if let title = section.title {
                result.append(Row(id: "heading-\(title)", content: .heading(title)))
            }
            for item in section.items {
                result.append(Row(id: item.id.uuidString, content: .item(item, index: index)))
                index += 1
            }
        }
        return result
    }

    private struct Row: Identifiable {
        enum Content {
            case heading(String)
            case item(ClipboardItem, index: Int)
        }

        let id: String
        let content: Content
    }
}
