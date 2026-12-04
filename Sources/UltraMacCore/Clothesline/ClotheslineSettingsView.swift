import SwiftUI

/// Clothesline settings, shown on the Screenshots page.
struct ClotheslineSettingsView: View {
    @AppStorage(ClotheslineController.soundKey) private var sound = true
    @AppStorage(ClotheslineController.showOnHangKey) private var showOnHang = true

    var body: some View {
        Section {
            Toggle("Play a sound when a screenshot hangs", isOn: $sound)
            Toggle("Bring the line down when a screenshot hangs", isOn: $showOnHang)
        } header: {
            Text("Clothesline")
        } footer: {
            Text("Click a card for its menu, or drag it into any app. Inspired by Tendedero by Alejandro Buján (MIT License).")
        }
    }
}
