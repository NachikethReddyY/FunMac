import AppKit
import SwiftUI

/// Where captures are saved, and which format each kind of capture uses.
struct ScreenshotSettingsView: View {
    var onFolderChange: () -> Void

    @State private var crosshair = ScreenshotSettings.crosshairEnabled()
    @State private var opensEditor = ScreenshotSettings.opensEditor()

    @State private var folder = ScreenshotSettings.saveFolder().path
    @State private var aiNaming = ScreenshotSettings.aiNamingEnabled()
    @State private var status = LocalModelStatus.current
    @State private var formats: [CaptureKind: ImageFormat] = Dictionary(uniqueKeysWithValues: CaptureKind.allCases.map {
        ($0, ScreenshotSettings.format(for: $0))
    })

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Save captures to")
                Text(folder)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack {
                    Button("Choose Folder…") { chooseFolder() }
                    Button("Use macOS Screenshot Folder") {
                        ScreenshotSettings.setSaveFolder(nil)
                        folder = ScreenshotSettings.saveFolder().path
                        onFolderChange()
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Open the editor after each capture", isOn: Binding(
                    get: { opensEditor },
                    set: { opensEditor = $0; ScreenshotSettings.setOpensEditor($0) }
                ))
                Text("Off: captures hang on the line. Click one there to open it in the editor, copy it, or delete it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Crosshair guides while selecting", isOn: Binding(
                    get: { crosshair },
                    set: { crosshair = $0; ScreenshotSettings.setCrosshair($0) }
                ))
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Name screenshots from their text", isOn: Binding(
                    get: { aiNaming },
                    set: { aiNaming = $0; ScreenshotSettings.setAINaming($0) }
                ))
                Text("Files are named yyyyMMdd_App_Short Title. The title comes from the model built into macOS, which runs on this Mac. Nothing is sent anywhere.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(status.message)
                    .font(.caption)
                    .foregroundStyle(status == .available ? Color.secondary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Format for each kind of capture")
                ForEach(CaptureKind.allCases, id: \.self) { kind in
                    Picker(kind.title, selection: Binding(
                        get: { formats[kind] ?? .png },
                        set: { newValue in
                            formats[kind] = newValue
                            ScreenshotSettings.setFormat(newValue, for: kind)
                        }
                    )) {
                        ForEach(ImageFormat.allCases, id: \.self) { format in
                            Text(format.title).tag(format)
                        }
                    }
                }
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = "Choose where Ultra Mac saves screenshots."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        ScreenshotSettings.setSaveFolder(url)
        folder = url.path
        onFolderChange()
    }
}
