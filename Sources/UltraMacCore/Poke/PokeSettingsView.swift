import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension PokeStyle {
    var title: String {
        switch self {
        case .glove: "Glove"
        case .hand: "Hand"
        case .paw: "Paw"
        case .arrow: "Arrow"
        }
    }

    /// SF Symbol drawn as the pointer for this style.
    var symbolName: String {
        switch self {
        case .glove: "hand.point.up.left"
        case .hand: "hand.point.up.left.fill"
        case .paw: "pawprint.fill"
        case .arrow: "cursorarrow"
        }
    }
}

/// Settings sections for Poke. Edits the bound `PokeSettings` directly; the
/// caller decides where it is saved.
public struct PokeSettingsView: View {
    @Binding private var settings: PokeSettings
    @StateObject private var soundImport = SoundImportState()

    public init(settings: Binding<PokeSettings>) {
        _settings = settings
    }

    public var body: some View {
        Section("Pointer") {
            Picker("Style", selection: $settings.style) {
                ForEach(PokeStyle.allCases, id: \.self) { style in
                    Label(style.title, systemImage: style.symbolName)
                        .tag(style)
                }
            }
            .pickerStyle(.segmented)

            ColorPicker("Color", selection: colorBinding, supportsOpacity: false)

            LabeledContent("Size") {
                HStack {
                    Slider(value: sizeBinding, in: PokeSettings.sizeRange, step: 1)
                        .accessibilityLabel("Pointer size")
                    Text("\(Int(settings.size)) pt")
                        .monospacedDigit()
                        .frame(width: 52, alignment: .trailing)
                }
            }
        }

        Section("Tap") {
            Slider(value: moodBinding, in: 0...1) {
                Text("Mood")
            } minimumValueLabel: {
                Text("Shy")
            } maximumValueLabel: {
                Text("Bold")
            }

            Toggle("Comic impact effects", isOn: $settings.flashes)
        }

        Section("Sound") {
            Toggle("Play a sound on each tap", isOn: $settings.soundEnabled)

            Picker("Sound", selection: $settings.soundChoice) {
                ForEach(PokeSoundChoice.allCases, id: \.self) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .disabled(!settings.soundEnabled)

            LabeledContent("Volume") {
                Slider(value: volumeBinding, in: 0...1) {
                    Text("Volume")
                } minimumValueLabel: {
                    Image(systemName: "speaker.fill").accessibilityHidden(true)
                } maximumValueLabel: {
                    Image(systemName: "speaker.wave.3.fill").accessibilityHidden(true)
                }
                .labelsHidden()
            }
            .disabled(!settings.soundEnabled)

            LabeledContent {
                Button("Import…", action: importSound)
                    .disabled(soundImport.inProgress)
                Button("Play") { PokeSound.play(settings: settings) }
                    .disabled(!PokeSound.shouldPlay(settings: settings))
            } label: {
                Text("Your own sound")
                if let error = soundImport.error { Text(error).foregroundStyle(.red) }
            }
        }
    }

    private func importSound() {
        soundImport.inProgress = true
        soundImport.error = nil
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.aiff, .wav, .mp3, .mpeg4Audio]
        Task {
            defer { soundImport.inProgress = false }
            guard await panel.begin() == .OK, let url = panel.url else { return }
            do {
                let filename = try await Task.detached(priority: .userInitiated) {
                    try PokeSound.importFile(url)
                }.value
                var updated = settings
                updated.customSoundFile = filename
                updated.soundChoice = .custom
                settings = updated
            } catch {
                soundImport.error = error.localizedDescription
            }
        }
    }

    @MainActor
    private final class SoundImportState: ObservableObject {
        @Published var inProgress = false
        @Published var error: String?
    }

    // MARK: - Bindings that keep values in range

    private var sizeBinding: Binding<Double> {
        Binding(
            get: { settings.size },
            set: { settings.size = PokeSettingsRules.size($0) }
        )
    }

    private var moodBinding: Binding<Double> {
        Binding(
            get: { settings.mood },
            set: { settings.mood = PokeSettingsRules.mood($0) }
        )
    }

    private var volumeBinding: Binding<Double> {
        Binding(
            get: { settings.volume },
            set: { settings.volume = PokeSettingsRules.volume($0) }
        )
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: {
                let rgb = PokeColorHex.parse(settings.colorHex)
                return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
            },
            set: { color in
                guard let rgb = Self.rgb(from: color) else { return }
                settings.colorHex = PokeColorHex.format(rgb)
            }
        )
    }

    /// Converts a picked colour to sRGB components. Returns nil when the
    /// colour has no sRGB equivalent, so the stored value is left alone.
    private static func rgb(from color: Color) -> PokeColorHex.RGB? {
        guard let nsColor = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        return PokeColorHex.RGB(
            red: Double(nsColor.redComponent),
            green: Double(nsColor.greenComponent),
            blue: Double(nsColor.blueComponent)
        )
    }
}
