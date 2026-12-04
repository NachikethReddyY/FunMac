import AppKit
import Combine
import SwiftUI

/// The panes of the Settings window, in toolbar order.
public enum SettingsPane: String, CaseIterable, Sendable {
    case general
    case permissions

    public var title: String {
        switch self {
        case .general: "General"
        case .permissions: "Permissions"
        }
    }

    public var symbol: String {
        switch self {
        case .general: "gearshape"
        case .permissions: "hand.raised"
        }
    }
}

/// One pane of the Settings window.
public struct SettingsPaneView: View {
    private let pane: SettingsPane
    private let model: LauncherModel

    public init(pane: SettingsPane, model: LauncherModel) {
        self.pane = pane
        self.model = model
    }

    public var body: some View {
        switch pane {
        case .general:
            GeneralSettingsView(model: model).frame(width: 560, height: 220)
        case .permissions:
            PermissionsSettingsView(checker: SystemPermissionChecker()).frame(width: 560, height: 470)
        }
    }
}

struct GeneralSettingsView: View {
    let model: LauncherModel

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(
                    get: { model.launchAtLogin.isEnabled },
                    set: { model.launchAtLogin.setEnabled($0) }
                )) {
                    Text("Open at login")
                    if let problem = model.launchAtLogin.errorMessage ?? model.launchAtLogin.hint {
                        Text(problem)
                    }
                }
                Toggle(isOn: Binding(get: { model.showsInMenuBar }, set: { model.showsInMenuBar = $0 })) {
                    Text("Show in menu bar")
                    Text("When hidden, open Ultra Mac from Finder or Spotlight.")
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { model.launchAtLogin.refresh() }
    }
}

/// Every macOS permission the app can use, with what needs it. Nothing is
/// asked for until a feature, or a button here, needs it.
struct PermissionsSettingsView: View {
    let checker: any PermissionChecking
    @State private var granted: Set<PermissionKind> = []
    private let refresh = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                ForEach(PermissionKind.allCases, id: \.self) { kind in
                    LabeledContent {
                        if granted.contains(kind) {
                            Label("Allowed", systemImage: "checkmark.circle.fill")
                                .symbolRenderingMode(.multicolor)
                                .foregroundStyle(.secondary)
                        } else {
                            Button(kind.requestTitle) { kind.request() }
                                .accessibilityLabel("\(kind.requestTitle) \(kind.title)")
                        }
                    } label: {
                        Text(kind.title)
                        Text(kind.reason)
                    }
                }
            } footer: {
                Text("Ultra Mac may need to be quit and reopened after you allow Screen Recording.")
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: read)
        .onReceive(refresh) { _ in read() }
    }

    private func read() {
        granted = Set(PermissionKind.allCases.filter(checker.isGranted))
    }
}
