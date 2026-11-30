import AppKit
import ApplicationServices
import CoreGraphics

/// Asks macOS for every permission FunMac uses, at launch, so FunMac appears
/// in each Privacy & Security list. macOS shows its own prompt only the first
/// time for each permission. The user still has to switch FunMac on.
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
