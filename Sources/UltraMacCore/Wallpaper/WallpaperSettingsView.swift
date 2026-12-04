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
        VStack(alignment: .leading, spacing: 14) {
            desktopControls
            Divider()
            gallery
            if let error = model.error {
                Text(error)
                    .foregroundStyle(.red)
            }
        }
        .padding(.vertical, 6)
        .task { model.loadImages() }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.image], allowsMultipleSelection: true) {
            model.importImages($0)
        }
    }

    private var gallery: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Wallpaper source", selection: $source) {
                    ForEach(Source.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                Spacer()
                Button {
                    showingImporter = true
                } label: {
                    Label("Import Images…", systemImage: "plus")
                }
                .disabled(!model.isEnabled || model.isImporting)
            }

            let images = model.images.filter(source.includes)
            if images.isEmpty {
                Text(source == .macOS ? "No installed macOS images found." : "Import an image to add it to your library.")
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

    private var desktopControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Display layout", selection: Binding(get: { model.layout }, set: model.setLayout)) {
                ForEach(WallpaperLayout.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Picker("Change wallpaper", selection: Binding(get: { model.rotationMinutes }, set: model.setRotation)) {
                Text("Manually").tag(0)
                Text("Every 5 minutes").tag(5)
                Text("Every 15 minutes").tag(15)
                Text("Every 30 minutes").tag(30)
                Text("Every hour").tag(60)
                Text("Every 3 hours").tag(180)
                Text("Every day").tag(1440)
            }
            if model.rotationMinutes > 0 {
                Toggle("Shuffle slideshow", isOn: Binding(get: { model.shuffle }, set: model.setShuffle))
            }
            HStack {
                HStack(spacing: 4) {
                    Button { model.stepWallpaper(by: -1) } label: {
                        Label("Previous Wallpaper", systemImage: "backward.end")
                            .labelStyle(.iconOnly)
                    }
                    .help("Previous wallpaper")
                    Button { model.stepWallpaper(by: 1) } label: {
                        Label("Next Wallpaper", systemImage: "forward.end")
                            .labelStyle(.iconOnly)
                    }
                    .help("Next wallpaper")
                }
                .disabled(model.images.isEmpty || model.isApplying)
                Spacer()
                if model.isApplying { ProgressView().controlSize(.small) }
                Button("Set Wallpaper") {
                    if let selectedImage { model.apply(selectedImage) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedImage == nil || model.isApplying)
            }
        }
        .disabled(!model.isEnabled)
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
