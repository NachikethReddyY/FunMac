import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class LidFoldModule: FunModule {
    static let settingsPrefix = "funmac.lid-fold."
    static let angleKey = settingsPrefix + "openAngle"

    let id = ModuleCatalog.lidFoldID
    let name = "Lid Fold"
    let symbol = "laptopcomputer"
    var summary: String { ModuleCatalog.lidFold.summary }

    private let defaults: UserDefaults
    private let controller = LidFoldController()
    private var isEnabled = false
    private var isPaused = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var actions: [FunAction] {
        // Keep the original action ID so existing custom shortcuts follow this feature.
        [FunAction(id: "wallpaper.fold", title: "Toggle Lid Fold", symbol: symbol) { [weak self] _ in
            guard let self, isEnabled else { return }
            setPaused(!isPaused)
        }]
    }

    var settingsView: AnyView? {
        AnyView(VStack(alignment: .leading, spacing: 8) {
            if isEnabled {
                Text(isPaused ? "Paused" : controller.status.message)
                    .foregroundStyle(.secondary)
                if isPaused {
                    Button("Resume Lid Fold") { self.setPaused(false) }
                } else {
                    if controller.status == .permissionRequired {
                        Button("Open Screen Recording Settings") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                    Button("Use Current Lid Angle as Open") {
                        if let angle = self.controller.calibrate() {
                            self.defaults.set(angle, forKey: Self.angleKey)
                        }
                    }
                    .disabled(!controller.canCalibrate)
                }
            } else {
                Text("Enable Lid Fold to use the MacBook’s lid-angle sensor. Requires Screen Recording.")
                    .foregroundStyle(.secondary)
            }
        })
    }

    func start(context: ActionContext) {
        isEnabled = true
        setPaused(defaults.bool(forKey: Self.settingsPrefix + "paused"))
    }

    func stop() {
        isEnabled = false
        controller.stop()
    }

    private func setPaused(_ paused: Bool) {
        isPaused = paused
        defaults.set(paused, forKey: Self.settingsPrefix + "paused")
        if paused {
            controller.stop()
        } else {
            if !ScreenCapturer.hasPermission { ScreenCapturer.requestPermission() }
            let angle = defaults.double(forKey: Self.angleKey)
            controller.start(openAngle: (55...165).contains(angle) ? angle : 105)
        }
    }
}
