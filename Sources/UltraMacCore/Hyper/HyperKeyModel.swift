import AppKit
import Observation

/// What the Hyper Key settings read and call. A thin view over `HyperKeyService`.
@MainActor
@Observable
public final class HyperKeyModel {
    public let service: HyperKeyService

    public init(service: HyperKeyService) {
        self.service = service
    }

    public var selectedKey: HyperKeyKey? { service.settings.key }
    public var includeShift: Bool { service.settings.includeShift }
    public var replaceWithGlyph: Bool { service.settings.replaceWithGlyph }
    public var tapAction: HyperKeyTapAction { service.settings.tapAction }
    /// False while the Hyper Key feature is not installed and enabled. Choices
    /// are saved but not applied until it is.
    public var isFeatureEnabled: Bool { service.isAllowed }
    public var isActive: Bool { service.isActive }
    public var needsAccessibility: Bool { service.needsAccessibility }
    public var needsInputMonitoring: Bool { service.needsInputMonitoring }
    public var errorMessage: String? { service.errorMessage }

    /// The dot's state: off, needs a permission, or active.
    public var status: HyperKeyStatus {
        HyperKeyStatus.from(
            keyChosen: selectedKey != nil,
            featureEnabled: isFeatureEnabled,
            isActive: isActive,
            needsAccessibility: needsAccessibility,
            needsInputMonitoring: needsInputMonitoring
        )
    }

    /// The caveat for the chosen key, such as Caps Lock stopping to toggle caps.
    public var caveat: String? { selectedKey?.caveat }

    /// Hint shown when Accessibility is missing.
    public var accessibilityHint: String? {
        needsAccessibility ? "Grant Accessibility to use Hyper Key. Keys stay normal until then." : nil
    }

    public func select(_ key: HyperKeyKey?) { service.setKey(key) }
    public func setIncludeShift(_ on: Bool) { service.setIncludeShift(on) }
    public func setReplaceWithGlyph(_ on: Bool) { service.setReplaceWithGlyph(on) }
    public func setTapAction(_ action: HyperKeyTapAction) { service.setTapAction(action) }
    public func restoreOriginalKeys() { service.restoreOriginalKeys() }
    public func refresh() { service.refreshPermission() }

    /// Hint shown when Input Monitoring is missing.
    public var inputMonitoringHint: String? {
        needsInputMonitoring ? "Allow Ultra Mac under Input Monitoring so Hyper Key can see the key. Keys stay normal until then." : nil
    }

    public func openInputMonitoringSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    public func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
