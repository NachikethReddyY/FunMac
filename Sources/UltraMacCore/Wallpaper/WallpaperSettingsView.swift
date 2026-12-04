import SwiftUI
import UniformTypeIdentifiers

struct WallpaperSettingsView: View {
    private enum Source: String, CaseIterable {
        case all = "All"
        case macOS = "macOS"
        case imported = "Imported"

        func includes(_ image: WallpaperImage) -> Bool {
            switch self {
            case .all: true
            case .macOS: !image.isImported
            case .imported: image.isImported
            }
        }
    }

    let model: WallpaperModel
    @State private var source: Source = .all
    @State private var selectedID: String?
    @State private var showingImporter = false

    private var selectedImage: WallpaperImage? {
        model.images.first { $0.id == (selectedID ?? model.appliedID) }
    }

    var body: some View {
        Section("Desktop") {
            Picker("Display layout", selection: Binding(get: { model.layout }, set: { model.setLayout($0) })) {
                ForEach(WallpaperLayout.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Picker("Change wallpaper", selection: Binding(get: { model.rotationMinutes }, set: { model.setRotation($0) })) {
                Text("Manually").tag(0)
                Text("Every 5 minutes").tag(5)
                Text("Every 15 minutes").tag(15)
                Text("Every 30 minutes").tag(30)
                Text("Every hour").tag(60)
                Text("Every 3 hours").tag(180)
                Text("Every day").tag(1440)
            }
            if model.rotationMinutes > 0 {
                Toggle("Shuffle", isOn: Binding(get: { model.shuffle }, set: { model.setShuffle($0) }))
            }
        }
        .disabled(!model.isEnabled)

        Section("Library") {
            HStack {
                Picker("Show", selection: $source) {
                    ForEach(Source.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                Spacer()
                Button("Import Images…") { showingImporter = true }
                    .disabled(!model.isEnabled || model.isImporting)
            }
            gallery
            HStack {
                Button { model.stepWallpaper(by: -1) } label: {
                    Label("Previous Wallpaper", systemImage: "chevron.backward").labelStyle(.iconOnly)
                }
                .help("Previous wallpaper")
                Button { model.stepWallpaper(by: 1) } label: {
                    Label("Next Wallpaper", systemImage: "chevron.forward").labelStyle(.iconOnly)
                }
                .help("Next wallpaper")
                Spacer()
                if model.isApplying { ProgressView().controlSize(.small) }
                Button("Set Wallpaper") {
                    if let selectedImage { model.apply(selectedImage) }
                }
                .disabled(selectedImage == nil)
            }
            .disabled(!model.isEnabled || model.isApplying || model.images.isEmpty)
            if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
        }
        .task { model.loadImages() }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.image], allowsMultipleSelection: true) {
            model.importImages($0)
        }
    }

    @ViewBuilder
    private var gallery: some View {
        let images = model.images.filter(source.includes)
        if images.isEmpty {
            Text(source == .macOS ? "No macOS wallpapers were found." : "Import an image to add it here.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 80)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 10)], spacing: 10) {
                ForEach(images) { image in
                    Button {
                        selectedID = image.id
                    } label: {
                        WallpaperTile(image: image, selected: selectedImage?.id == image.id)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(image.name)
                    .accessibilityAddTraits(selectedImage?.id == image.id ? .isSelected : [])
                    .contextMenu {
                        Button("Set Wallpaper") { model.apply(image) }
                            .disabled(!model.isEnabled || model.isApplying)
                    }
                }
            }
        }
    }
}

private struct WallpaperTile: View {
    let image: WallpaperImage
    let selected: Bool
    @State private var thumbnail: CGImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Rectangle()
                .fill(.quaternary)
                .aspectRatio(16 / 10.0, contentMode: .fit)
                .overlay {
                    if let thumbnail {
                        GeometryReader { geometry in
                            Image(decorative: thumbnail, scale: 1)
                                .resizable()
                                .scaledToFill()
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .clipped()
                        }
                    } else {
                        Image(systemName: "photo").foregroundStyle(.secondary)
                    }
                }
                .clipShape(.rect(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 3)
                }
            Text(image.name)
                .font(.caption)
                .lineLimit(1)
        }
        .contentShape(.rect)
        .help(image.name)
        .task(id: image.id) {
            let url = image.url
            let result = await Task.detached(priority: .utility) {
                WallpaperImage.thumbnail(at: url, maxSize: 360)
            }.value
            if !Task.isCancelled { thumbnail = result }
        }
    }
}
