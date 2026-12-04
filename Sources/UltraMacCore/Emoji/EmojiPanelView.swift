import SwiftUI

struct EmojiPanelView: View {
    @Bindable var model: EmojiPanelModel

    private let gridSpacing: CGFloat = 4
    private let cellSize: CGFloat = 52

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                if model.gifs != nil { modePicker }
                PanelSearchField(
                    text: model.query,
                    placeholder: gifs?.searchPlaceholder ?? "Search Emoji & Symbols",
                    onChange: { model.query = $0 },
                    registerFocus: { model.focusSearch = $0 }
                )
                if gifs == nil { categoryPicker }
            }

            if let gifs {
                GIFGridView(model: gifs)
                gifFooter(gifs)
            } else {
                if model.sections.isEmpty {
                    emptyState.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    grid
                }
                footer
            }
        }
        .padding([.horizontal, .bottom], 12)
        .padding(.top, 4)
        .frame(minWidth: 480, maxWidth: .infinity, minHeight: 320, maxHeight: .infinity)
    }

    /// The GIF model while GIF mode is showing.
    private var gifs: GIFPanelModel? { model.mode == .gifs ? model.gifs : nil }

    private var modePicker: some View {
        Picker("Mode", selection: Binding(
            get: { model.mode },
            set: {
                model.mode = $0
                model.restoreCursor()
            }
        )) {
            Text("Emoji").tag(PickerMode.emoji)
            Text("GIFs").tag(PickerMode.gifs)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("⌘1 / ⌘2")
    }

    private var categoryPicker: some View {
        Picker("Category", selection: $model.category) {
            Text("All").tag(Optional<EmojiCategory>.none)
            ForEach(EmojiCategory.allCases.filter(\.isEmoji), id: \.self) { category in
                Text(category.title).tag(Optional(category))
            }
            Divider()
            ForEach(EmojiCategory.allCases.filter { !$0.isEmoji }, id: \.self) { category in
                Text(category.title).tag(Optional(category))
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
    }

    private var grid: some View {
        GeometryReader { geometry in
            let count = max(1, Int((geometry.size.width - 24) / 56))
            ScrollViewReader { scroller in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(cellSize), spacing: gridSpacing), count: count), alignment: .leading, spacing: gridSpacing, pinnedViews: [.sectionHeaders]) {
                        ForEach(Array(model.sections.enumerated()), id: \.element.id) { sectionIndex, section in
                            Section {
                                ForEach(Array(section.records.enumerated()), id: \.element.id) { recordIndex, record in
                                    let index = model.sections.prefix(sectionIndex).reduce(0) { $0 + $1.records.count } + recordIndex
                                    cell(record, index: index)
                                        .id(cellID(section.id, record))
                                }
                            } header: {
                                Text(section.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 4)
                                    .background(.regularMaterial)
                                    .accessibilityAddTraits(.isHeader)
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .onAppear { model.columns = count }
                .onChange(of: count) { _, value in model.columns = value }
                .onChange(of: model.selection.index) { _, _ in
                    if let id = selectedCellID { scroller.scrollTo(id) }
                }
                .onChange(of: model.query) { _, _ in
                    if let id = selectedCellID { scroller.scrollTo(id, anchor: .bottom) }
                }
            }
        }
    }

    private func cellID(_ section: String, _ record: EmojiRecord) -> String {
        "\(section)/\(record.id)"
    }

    private var selectedCellID: String? {
        var index = model.selection.index
        for section in model.sections {
            if index < section.records.count { return cellID(section.id, section.records[index]) }
            index -= section.records.count
        }
        return nil
    }

    private func cell(_ record: EmojiRecord, index: Int) -> some View {
        let selected = index == model.selection.index
        return Text(record.character)
            .font(.system(size: 32))
            .frame(width: cellSize, height: cellSize)
            .background {
                if selected { RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.25)) }
            }
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .onTapGesture { model.select(index: index) }
            .simultaneousGesture(TapGesture(count: 2).onEnded { model.perform(.paste, on: record) })
            .contextMenu { EmojiContextMenu(record: record, model: model) }
            .accessibilityLabel(record.displayName)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { model.select(index: index) }
            .accessibilityAction(named: "Paste") { model.perform(.paste, on: record) }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !model.query.isEmpty {
            VStack(spacing: 12) {
                ContentUnavailableView.search(text: model.query)
                switch model.suggestion {
                case .idle, .none:
                    if model.suggestion == .none {
                        Text("No suggestions").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let message = EmojiSuggestions.message(for: .current) {
                        Text(message).font(.subheadline).foregroundStyle(.secondary)
                    } else if model.canSuggest {
                        Button("Suggest with Apple Intelligence") { model.suggestNow() }
                    }
                case .thinking:
                    ProgressView("Asking Apple Intelligence…")
                case .unavailable(let message):
                    Text(message).font(.subheadline).foregroundStyle(.secondary)
                case .found: EmptyView()
                }
            }
        } else {
            ContentUnavailableView("No Emoji or Symbols", systemImage: "face.smiling")
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let selected = model.selected {
                Text(selected.character).font(.system(size: 24))
                Text(selected.displayName).lineLimit(1)
                Spacer(minLength: 4)
                if model.suggestion == .thinking {
                    ProgressView().controlSize(.small).accessibilityLabel("Asking Apple Intelligence")
                }
                Button("Actions") { model.showActions() }
                    .keyboardShortcut("k", modifiers: .command)
            } else {
                Spacer()
            }
            Text("↩ Paste   ⌘K Actions   esc Close")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .font(.subheadline)
    }

    private func gifFooter(_ gifs: GIFPanelModel) -> some View {
        HStack(spacing: 8) {
            if gifs.isPreparing {
                ProgressView().controlSize(.small)
                Text("Preparing GIF…").lineLimit(1)
            } else if let notice = gifs.notice {
                Text(notice).foregroundStyle(.red).lineLimit(2)
            } else if gifs.pageFailed {
                Text("Couldn't load more GIFs.").lineLimit(1)
                Button("Try Again") { gifs.retry() }
            } else if let selected = gifs.selected {
                Text(selected.title.isEmpty ? "GIF" : selected.title).lineLimit(1)
            }
            Spacer(minLength: 4)
            if gifs.selected != nil {
                Button("Actions") { model.showActions() }
                    .keyboardShortcut("k", modifiers: .command)
            }
            Text(gifs.isPreparing ? "esc Cancel" : "↩ Paste   ⌘K Actions   esc Close")
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(gifs.attribution)
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .font(.subheadline)
    }
}
