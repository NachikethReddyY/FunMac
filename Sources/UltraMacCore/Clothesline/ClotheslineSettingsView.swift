import SwiftUI

/// Clothesline settings, shown on the Screenshots page.
struct ClotheslineSettingsView: View {
    @AppStorage(ClotheslineController.soundKey) private var sound = true
    @AppStorage(ClotheslineController.showOnHangKey) private var showOnHang = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Play a pop when a screenshot hangs", isOn: $sound)
            Toggle("Bring the line down when a screenshot hangs", isOn: $showOnHang)
            Text("Every capture is saved to \(ScreenshotSettings.saveFolder().path) and hangs on the line. Click a card to copy it, drag it into any app, or right-click to take it down. The line's own shortcut is ⌃⌥V, and you can change it above. Cards fly in from the spot where the capture was taken.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("The clothesline is inspired by Tendedero by Alejandro Buján (MIT License). See THIRD_PARTY_NOTICES.md.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
