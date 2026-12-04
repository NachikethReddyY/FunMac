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

    var settingsView: AnyView? { AnyView(LidFoldSettings(module: self)) }

    fileprivate var statusText: String {
        if !isEnabled { return "Turn on Lid Fold to use the lid-angle sensor." }
        return isPaused ? "Paused" : controller.status.message
    }

    fileprivate var needsScreenRecording: Bool {
        isEnabled && !isPaused && controller.status == .permissionRequired
    }

    fileprivate var canCalibrate: Bool { isEnabled && !isPaused && controller.canCalibrate }
    fileprivate var showsResume: Bool { isEnabled && isPaused }

    fileprivate func resume() { setPaused(false) }

    fileprivate func calibrate() {
        if let angle = controller.calibrate() { defaults.set(angle, forKey: Self.angleKey) }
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

private struct LidFoldSettings: View {
    let module: LidFoldModule

    var body: some View {
        Section {
            LabeledContent("Status") {
                Text(module.statusText)
                if module.showsResume { Button("Resume") { module.resume() } }
            }
            if module.needsScreenRecording {
                LabeledContent {
                    Button("Open System Settings…") { NSWorkspace.shared.open(PermissionKind.screenRecording.settingsURL) }
                } label: {
                    Text("Screen Recording")
                    Text(PermissionKind.screenRecording.reason)
                }
            }
            LabeledContent {
                Button("Use Current Angle") { module.calibrate() }
                    .disabled(!module.canCalibrate)
            } label: {
                Text("Open position")
                Text("Open the lid as you normally use it, then set it here.")
            }
        } header: {
            Text("Lid")
        } footer: {
            Text("Needs a MacBook with a lid-angle sensor, and Screen Recording.")
        }
    }
}
