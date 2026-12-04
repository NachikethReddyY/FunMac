import Foundation

/// The one-glance state of Hyper Key, shown as a dot in the menu bar and in Settings.
public enum HyperKeyStatus: Equatable, Sendable {
    /// No Hyper key is chosen, or the feature is not enabled.
    case off
    /// A Hyper key is chosen but a permission is missing, so keys are normal.
    case needsPermission
    /// The remap and the tap are running.
    case active

    public static func from(
        keyChosen: Bool,
        featureEnabled: Bool,
        isActive: Bool,
        needsAccessibility: Bool,
        needsInputMonitoring: Bool
    ) -> HyperKeyStatus {
        guard keyChosen, featureEnabled else { return .off }
        if isActive && !needsAccessibility && !needsInputMonitoring { return .active }
        return .needsPermission
    }

    public var title: String {
        switch self {
        case .off: "Off"
        case .needsPermission: "Needs permission"
        case .active: "Active"
        }
    }
}
