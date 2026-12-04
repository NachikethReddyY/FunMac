import ApplicationServices
import Foundation

/// Converts between Accessibility and AppKit screen coordinates.
public enum ScreenSpace {
    /// AX rects are global with a top-left origin on the primary screen; AppKit's are bottom-left.
    public static func appKitRect(fromAX rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Whether `rect` can be one word on screen. Apps that do not really know
    /// their text bounds answer with empty rects or the whole view.
    public static func isPlausibleWordBox(_ rect: CGRect, window: CGRect?) -> Bool {
        guard rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.size.width > 0.5, rect.size.height > 0.5,
              rect.size.width <= 1600, rect.size.height <= 120
        else { return false }
        guard let window else { return true }
        return window.insetBy(dx: -8, dy: -8).contains(CGPoint(x: rect.midX, y: rect.midY))
    }
}

/// What kind of thing has the focus, from its Accessibility attributes alone.
public enum FieldClassifier {
    // The same lists as SystemTextInserter.takesText.
    private static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    private static let otherRoles: Set<String> = [
        "AXButton", "AXLink", "AXImage", "AXStaticText", "AXList", "AXOutline", "AXTable", "AXRow", "AXCell",
        "AXWebArea", "AXMenuItem", "AXCheckBox", "AXRadioButton", "AXSlider", "AXTabGroup",
    ]

    public static func kind(role: String?, subrole: String?, valueSettable: Bool?, hasSelectedRange: Bool) -> FieldKind {
        let role = role ?? ""
        if textRoles.contains(role) { return .text }
        if otherRoles.contains(role) { return .notText }
        return valueSettable == true && hasSelectedRange ? .text : .unknown
    }

    /// A password field, or secure keyboard entry is on. Its text is never read.
    public static func isSecure(subrole: String?, secureInput: Bool) -> Bool {
        secureInput || subrole == kAXSecureTextFieldSubrole
    }
}
