import SwiftUI

/// The highlighted item in full, with where and when it was copied.
struct ClipboardPreviewView: View {
    let item: ClipboardItem
    let model: ClipboardPanelModel

    var body: some View {
        let available = model.isAvailable(item)
        VStack(alignment: .leading, spacing: 8) {
            content(available: available)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider()
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(origin)
                    Text(ClipboardFormat.summary(for: item))
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                Spacer(minLength: 0)
                Button("Paste") { model.paste(item) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!available)
                Menu {
                    ClipboardCommands(item: item, model: model)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More")
                .accessibilityLabel("More")
            }
        }
    }

    private var origin: String {
        let copied = "Copied \(item.lastUsedAt.formatted(date: .numeric, time: .shortened))"
        guard let app = item.sourceAppName, !app.isEmpty else { return copied }
        return "\(app) · \(copied)"
    }

    @ViewBuilder
    private func content(available: Bool) -> some View {
        switch item.payload {
        case .text(let text), .richText(_, let text):
            ClipboardTextPreview(text: text)
                .id(item.id)
        case .image(let fileName, let width, let height):
            if available {
                ClipboardImagePreview(
                    fileName: fileName, imageStore: model.imageStore, width: width, height: height
                )
                .id(item.id)
            } else {
                ContentUnavailableView("Image no longer available", systemImage: "photo.badge.exclamationmark")
            }
        case .files(let urls):
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(urls.enumerated()), id: \.offset) { _, url in
                        fileRow(url)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(item.id)
        }
    }

    private func fileRow(_ url: URL) -> some View {
        let exists = FileManager.default.fileExists(atPath: url.path)
        return HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(url.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(exists ? url.path : "Missing · \(url.path)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
        }
        .opacity(exists ? 1 : 0.5)
    }
}

/// Paste, copy, pin and delete: the More menu and each row's context menu.
struct ClipboardCommands: View {
    let item: ClipboardItem
    let model: ClipboardPanelModel

    var body: some View {
        let available = model.isAvailable(item)
        Group {
            Button("Paste") { model.paste(item) }
                .keyboardShortcut(.return, modifiers: [])
            Button("Paste as Plain Text") { model.paste(item, asPlainText: true) }
                .keyboardShortcut(.return, modifiers: .shift)
            Button("Copy") { model.copy(item) }
                .keyboardShortcut("c")
        }
        .disabled(!available)
        Button(item.pinned ? "Unpin" : "Pin") { model.togglePin(item) }
            .keyboardShortcut("p")
        Button("Delete", role: .destructive) { model.delete(item) }
            .keyboardShortcut(.delete)
        Divider()
        Button("Clear History…", role: .destructive) { model.clearHistory() }
    }
}

private struct ClipboardTextPreview: View {
    let text: String

    var body: some View {
        let shown = ClipboardFormat.preview(text)
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: shown.text)
                    .font(.system(.body, design: ClipboardFormat.looksLikeCode(shown.text) ? .monospaced : .default))
                    .textSelection(.enabled)
                if shown.isTruncated {
                    Text("…")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Preview shortened")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ClipboardImagePreview: View {
    let fileName: String
    let imageStore: ClipboardImageStore
    let width: Int
    let height: Int

    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        // Small images are shown at their size, not blown up.
                        .frame(maxWidth: CGFloat(width), maxHeight: CGFloat(height))
                        .accessibilityLabel("Copied image")
                } else if failed {
                    ContentUnavailableView("Image no longer available", systemImage: "photo.badge.exclamationmark")
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text("\(width) × \(height)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .task {
            image = await ClipboardImages.thumbnail(
                fileName: fileName, in: imageStore, maxPixels: ClipboardImages.previewPixels
            )
            failed = image == nil
        }
    }
}
