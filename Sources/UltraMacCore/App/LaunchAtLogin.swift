import Observation
import ServiceManagement

/// Where macOS stands on launching Ultra Mac at login.
public enum LaunchAtLoginStatus: Equatable, Sendable {
    case enabled
    case notRegistered
    /// Registered, but the user still has to allow it in System Settings.
    case requiresApproval
    /// macOS cannot find the app bundle to register.
    case notFound
}

/// Registers or unregisters the app itself as a login item. This only
/// launches the app; Poke always starts off, whatever this says.
@MainActor
public protocol LaunchAtLoginControlling {
    var status: LaunchAtLoginStatus { get }
    func setEnabled(_ enabled: Bool) throws
}

/// Wraps `SMAppService.mainApp`.
@MainActor
public struct SystemLaunchAtLogin: LaunchAtLoginControlling {
    public init() {}

    public var status: LaunchAtLoginStatus {
        switch SMAppService.mainApp.status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notFound: .notFound
        case .notRegistered: .notRegistered
        @unknown default: .notRegistered
        }
    }

    public func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

/// State behind the "Launch Ultra Mac at login" toggle.
@MainActor
@Observable
public final class LaunchAtLoginModel {
    public static let approvalHint = "Approve Ultra Mac in System Settings > General > Login Items"
    public static let notFoundHint = "macOS cannot find Ultra Mac. Move it to Applications and try again."

    /// True when the app is registered, including while approval is pending.
    public private(set) var isEnabled = false
    public private(set) var status: LaunchAtLoginStatus = .notRegistered
    /// Short line to show under the toggle, if macOS needs the user to act.
    public private(set) var hint: String?
    /// Set when a register or unregister call failed. Cleared on the next success.
    public private(set) var errorMessage: String?

    private let controller: LaunchAtLoginControlling

    public init(controller: LaunchAtLoginControlling) {
        self.controller = controller
        refresh()
    }

    /// Re-reads the status from macOS, for example when the panel opens.
    public func refresh() {
        apply(controller.status)
    }

    public func setEnabled(_ enabled: Bool) {
        do {
            try controller.setEnabled(enabled)
            errorMessage = nil
        } catch {
            errorMessage = "Could not change launch at login: \(error.localizedDescription)"
        }
        // Always re-read, so a failed change leaves the toggle showing reality.
        refresh()
    }

    private func apply(_ status: LaunchAtLoginStatus) {
        self.status = status
        isEnabled = status == .enabled || status == .requiresApproval
        switch status {
        case .requiresApproval: hint = Self.approvalHint
        case .notFound: hint = Self.notFoundHint
        case .enabled, .notRegistered: hint = nil
        }
    }
}
