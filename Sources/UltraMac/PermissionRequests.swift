import AppKit
import ApplicationServices
import CoreGraphics

/// Asks macOS for every permission Ultra Mac uses, at launch, so Ultra Mac appears
/// in each Privacy & Security list. macOS shows its own prompt only the first
/// time for each permission. The user still has to switch Ultra Mac on.
@MainActor
enum PermissionRequests {
    static func requestMissing() {
        if !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
        }
        if !CGPreflightListenEventAccess() {
            _ = CGRequestListenEventAccess()
        }
        if !AXIsProcessTrusted() {
            let promptKey = "AXTrustedCheckOptionPrompt"
            _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
        }
    }
}
