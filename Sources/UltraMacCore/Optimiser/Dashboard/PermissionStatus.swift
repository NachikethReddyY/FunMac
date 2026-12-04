import AppKit
import ApplicationServices
import AVFoundation
import CoreGraphics
import IOKit.hid
import ServiceManagement
import SwiftUI

/// Permissions the optimiser and its related features rely on.
public enum PermissionKind: String, CaseIterable, Sendable, Hashable {
    case fullDiskAccess
    case microphone
    case accessibility
    case screenRecording
    case inputMonitoring
    case loginItem

    public var title: String {
        switch self {
        case .fullDiskAccess: "Full Disk Access"
        case .microphone: "Microphone"
        case .accessibility: "Accessibility"
        case .screenRecording: "Screen Recording"
        case .inputMonitoring: "Input Monitoring"
        case .loginItem: "Login Item"
        }
    }

    public var reason: String {
        switch self {
        case .fullDiskAccess: "Needed to watch folders such as Downloads, Documents and Desktop."
        case .microphone: "Needed for Dictation."
        case .accessibility: "Needed for Poke, Presentation Mode and Dictation."
        case .screenRecording: "Needed to take screenshots."
        case .inputMonitoring: "Needed for the Hyper Key."
        case .loginItem: "Needed to start at login."
        }
    }

    public var settingsURL: URL {
        switch self {
        case .fullDiskAccess:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
        case .microphone:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!
        case .accessibility:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        case .screenRecording:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        case .inputMonitoring:
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
        case .loginItem:
            URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!
        }
    }
}

/// Small seam so the panel can be previewed and tested without live systems.
public protocol PermissionChecking: Sendable {
    func isGranted(_ kind: PermissionKind) -> Bool
}

public struct SystemPermissionChecker: PermissionChecking {
    public init() {}

    public func isGranted(_ kind: PermissionKind) -> Bool {
        switch kind {
        case .fullDiskAccess:
            // Best-effort heuristic: a sandboxed/protected app cannot list
            // ~/Library/Safari without Full Disk Access. This is a guess, not
            // an authoritative TCC check — the folder may simply not exist —
            // but macOS exposes no direct "is FDA granted" API.
            let safari = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Safari")
            return (try? FileManager.default.contentsOfDirectory(atPath: safari.path)) != nil

        case .microphone:
            return AVCaptureDevice.authorizationStatus(for: .audio) == .authorized

        case .accessibility:
            return AXIsProcessTrusted()

        case .screenRecording:
            return CGPreflightScreenCaptureAccess()

        case .inputMonitoring:
            return IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted

        case .loginItem:
            return SMAppService.mainApp.status == .enabled
        }
    }
}

/// Every permission with a text status pill, its purpose, and two actions.
public struct PermissionsPanelView: View {
    private let checker: any PermissionChecking
    @State private var grants: [PermissionKind: Bool] = [:]

    public init(checker: any PermissionChecking) {
        self.checker = checker
    }

    public var body: some View {
        List(PermissionKind.allCases, id: \.self) { kind in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(kind.title)
                        .font(.headline)
                    Spacer(minLength: 8)
                    statusPill(granted: isGranted(kind))
                }
                Text(kind.reason)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button("Open Settings") {
                        NSWorkspace.shared.open(kind.settingsURL)
                    }
                    .buttonStyle(.bordered)
                    Button("Check again", action: refresh)
                        .buttonStyle(.bordered)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .contain)
        }
        .navigationTitle("Permissions")
        .onAppear(perform: refresh)
    }

    private func isGranted(_ kind: PermissionKind) -> Bool {
        grants[kind] ?? checker.isGranted(kind)
    }

    private func refresh() {
        var next: [PermissionKind: Bool] = [:]
        for kind in PermissionKind.allCases {
            next[kind] = checker.isGranted(kind)
        }
        grants = next
    }

    private func statusPill(granted: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: granted ? "checkmark.circle.fill" : "xmark.circle.fill")
            Text(granted ? "Granted" : "Not granted")
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(.quaternary, in: Capsule())
        .foregroundStyle(granted ? Color.green : Color.orange)
        .accessibilityLabel(granted ? "Granted" : "Not granted")
    }
}
