import AppKit
import ApplicationServices
import Carbon

/// Reads and edits the focused field through Accessibility, off the main thread.
///
/// Nothing is read from a password field, while secure keyboard entry is on, or
/// from a blocked app. Nothing read here is kept or logged.
@MainActor
public final class AXFieldAccess: FieldAccessing {
    private let ownPID: pid_t
    private let timeout: Float
    private let queue = DispatchQueue(label: "app.funmac.writing.ax", qos: .userInitiated)

    public init(ownPID: pid_t = ProcessInfo.processInfo.processIdentifier, timeout: Float = 0.15) {
        self.ownPID = ownPID
        self.timeout = timeout
    }

    public var isTrusted: Bool { AXIsProcessTrusted() }

    public func focusedField() async -> FieldSnapshot? {
        guard isTrusted, let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ownPID,
              WritingAppRules.access(bundleID: app.bundleIdentifier) != .blocked
        else { return nil }
        let pid = app.processIdentifier
        let bundleID = app.bundleIdentifier
        let name = app.localizedName
        let screenHeight = NSScreen.screens.first?.frame.height
        let timeout = timeout
        return await onQueue {
            let root = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root, timeout)
            guard let field = AXCalls.element(root, kAXFocusedUIElementAttribute, timeout: timeout) else { return nil }
            // An app that will not say what this is might be hiding a password.
            guard case .known(let subrole) = AXCalls.subrole(field) else { return nil }
            let role = AXCalls.string(field, kAXRoleAttribute)
            let settable = AXCalls.isSettable(field, kAXValueAttribute)
            var snapshot = FieldSnapshot(pid: pid, bundleID: bundleID, appName: name, field: AXHandle(field))
            if FieldClassifier.isSecure(subrole: subrole, secureInput: IsSecureEventInputEnabled()) {
                snapshot.isSecure = true
                snapshot.kind = FieldClassifier.kind(
                    role: role, subrole: subrole, valueSettable: settable, hasSelectedRange: false)
                return snapshot
            }
            snapshot.length = AXCalls.integer(field, kAXNumberOfCharactersAttribute)
            snapshot.visible = AXCalls.span(field, kAXVisibleCharacterRangeAttribute)
            snapshot.selection = AXCalls.span(field, kAXSelectedTextRangeAttribute)
            snapshot.kind = FieldClassifier.kind(
                role: role, subrole: subrole, valueSettable: settable, hasSelectedRange: snapshot.selection != nil)
            let window = AXCalls.element(field, kAXWindowAttribute, timeout: timeout)
                ?? AXCalls.element(root, kAXFocusedWindowAttribute, timeout: timeout)
            if let window, let screenHeight, let frame = AXCalls.frame(window) {
                snapshot.windowFrame = ScreenSpace.appKitRect(fromAX: frame, primaryScreenHeight: screenHeight)
            }
            return snapshot
        }
    }

    public func text(in field: FieldSnapshot, span: TextSpan) async -> String? {
        guard mayRead(field) else { return nil }
        let timeout = timeout
        return await onQueue { AXCalls.text(field, span: span, timeout: timeout) }
    }

    public func bounds(in field: FieldSnapshot, spans: [TextSpan]) async -> [TextSpan: CGRect] {
        guard mayRead(field), let screenHeight = NSScreen.screens.first?.frame.height else { return [:] }
        let timeout = timeout
        let wanted = Array(spans.prefix(WritingLimits.maxLiveIssues))
        return await onQueue {
            let element = field.field.element
            AXUIElementSetMessagingTimeout(element, timeout)
            guard AXCalls.isOpen(element) else { return [:] }
            var boxes: [TextSpan: CGRect] = [:]
            for span in wanted where span.location >= 0 && span.length > 0 {
                if IsSecureEventInputEnabled() { return [:] }
                let (error, rect) = AXCalls.bounds(element, span: span)
                // A hung app would cost the whole timeout for every word.
                if error == .cannotComplete { break }
                guard let rect else { continue }
                let box = ScreenSpace.appKitRect(fromAX: rect, primaryScreenHeight: screenHeight)
                if ScreenSpace.isPlausibleWordBox(box, window: field.windowFrame) { boxes[span] = box }
            }
            return boxes
        }
    }

    public func replace(_ span: TextSpan, expecting flagged: String, with replacement: String,
                        in field: FieldSnapshot) async -> ReplaceOutcome {
        // A paste goes to the front app, so the field has to still be in it.
        guard mayRead(field), NSWorkspace.shared.frontmostApplication?.processIdentifier == field.pid
        else { return .failed }
        let timeout = timeout
        return await onQueue {
            AXCalls.replace(span, expecting: flagged, with: replacement, in: field, timeout: timeout)
        }
    }

    /// The main-actor half of the privacy check; `AXCalls.isOpen` is the other.
    private func mayRead(_ field: FieldSnapshot) -> Bool {
        isTrusted && !field.isSecure && !IsSecureEventInputEnabled() && field.pid != ownPID
            && WritingAppRules.access(bundleID: field.bundleID) != .blocked
            && WritingAppRules.access(bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier) != .blocked
    }

    private func onQueue<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }
}

/// Plain Accessibility calls, safe to make from any thread.
enum AXCalls {
    enum Subrole {
        /// The app answered; nil means the element has none.
        case known(String?)
        case unavailable
    }

    static func value(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }

    static func string(_ element: AXUIElement, _ key: String) -> String? {
        value(element, key) as? String
    }

    static func integer(_ element: AXUIElement, _ key: String) -> Int? {
        (value(element, key) as? NSNumber)?.intValue
    }

    static func element(_ parent: AXUIElement, _ key: String, timeout: Float) -> AXUIElement? {
        guard let value = value(parent, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element, timeout)
        return element
    }

    static func subrole(_ element: AXUIElement) -> Subrole {
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &value) {
        case .success: return .known(value as? String)
        case .noValue, .attributeUnsupported: return .known(nil)
        default: return .unavailable
        }
    }

    static func isSettable(_ element: AXUIElement, _ key: String) -> Bool? {
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(element, key as CFString, &settable) == .success else { return nil }
        return settable.boolValue
    }

    static func span(_ element: AXUIElement, _ key: String) -> TextSpan? {
        guard let value = value(element, key), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0, range.length >= 0
        else { return nil }
        return TextSpan(location: range.location, length: range.length)
    }

    /// In AX coordinates.
    static func frame(_ window: AXUIElement) -> CGRect? {
        guard let position = value(window, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = value(window, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &frame.size)
        else { return nil }
        return frame
    }

    /// In AX coordinates.
    static func bounds(_ element: AXUIElement, span: TextSpan) -> (AXError, CGRect?) {
        var range = CFRange(location: span.location, length: span.length)
        guard let wanted = AXValueCreate(.cfRange, &range) else { return (.failure, nil) }
        var result: CFTypeRef?
        let error = AXUIElementCopyParameterizedAttributeValue(
            element, kAXBoundsForRangeParameterizedAttribute as CFString, wanted, &result)
        guard error == .success, let result, CFGetTypeID(result) == AXValueGetTypeID() else { return (error, nil) }
        var rect = CGRect.zero
        guard AXValueGetValue(result as! AXValue, .cgRect, &rect) else { return (error, nil) }
        return (error, rect)
    }

    /// Whether the element's text may be read right now. Asked again before every read.
    static func isOpen(_ element: AXUIElement) -> Bool {
        guard !IsSecureEventInputEnabled(), case .known(let subrole) = subrole(element) else { return false }
        return !FieldClassifier.isSecure(subrole: subrole, secureInput: IsSecureEventInputEnabled())
    }

    static func text(_ field: FieldSnapshot, span: TextSpan, timeout: Float) -> String? {
        let element = field.field.element
        AXUIElementSetMessagingTimeout(element, timeout)
        guard !field.isSecure, span.location >= 0, span.length >= 0, span.length <= Int.max - span.location,
              isOpen(element)
        else { return nil }
        var range = CFRange(location: span.location, length: span.length)
        if let wanted = AXValueCreate(.cfRange, &range) {
            var result: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(
                element, kAXStringForRangeParameterizedAttribute as CFString, wanted, &result) == .success,
               let text = result as? String, text.utf16.count == span.length {
                return IsSecureEventInputEnabled() ? nil : text
            }
        }
        // The whole value, only for fields known to be small.
        guard let length = field.length, length <= WritingLimits.selectionCharacters, isOpen(element),
              let whole = string(element, kAXValueAttribute), !IsSecureEventInputEnabled()
        else { return nil }
        return TextEdits.substring(whole, span)
    }

    static func replace(_ span: TextSpan, expecting flagged: String, with replacement: String,
                        in field: FieldSnapshot, timeout: Float) -> ReplaceOutcome {
        let element = field.field.element
        AXUIElementSetMessagingTimeout(element, timeout)
        guard !field.isSecure, isOpen(element) else { return .failed }
        guard text(field, span: span, timeout: timeout) == flagged else { return .stale }
        guard select(span, in: element) else { return .failed }
        guard isSettable(element, kAXSelectedTextAttribute) == true else {
            return selectedOnly(field, timeout: timeout)
        }
        let countBefore = integer(element, kAXNumberOfCharactersAttribute)
        guard isOpen(element) else { return .failed }
        let error = AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, replacement as CFString)
        // The app may still be working on it, so a paste could insert it twice.
        if error == .cannotComplete { return .failed }

        let written = TextSpan(location: span.location, length: replacement.utf16.count)
        let result = settle(accepted: error == .success) {
            // The field may have grown past the length seen earlier.
            var now = field
            now.length = integer(element, kAXNumberOfCharactersAttribute)
            return readBack(
                atSpan: text(now, span: span, timeout: timeout),
                atWritten: text(now, span: written, timeout: timeout),
                countBefore: countBefore, countAfter: now.length,
                span: span, flagged: flagged, replacement: replacement)
        }
        switch result {
        case .replaced: return .replaced
        case .unclear: return .failed
        case .unchanged:
            // An app that accepted the text may still apply it, so a paste could insert it twice.
            if error == .success { return .failed }
            return select(span, in: element) ? selectedOnly(field, timeout: timeout) : .failed
        }
    }

    /// What the field shows after being asked to take a replacement.
    enum ReadBack: Equatable { case replaced, unchanged, unclear }

    static func readBack(atSpan: String?, atWritten: String?, countBefore: Int?, countAfter: Int?,
                         span: TextSpan, flagged: String, replacement: String) -> ReadBack {
        let unchanged = atSpan == flagged
        guard atWritten == replacement else { return unchanged ? .unchanged : .unclear }
        // A shorter replacement that starts the old word reads the same
        // whether or not anything happened; the character count tells.
        guard unchanged, replacement != flagged, flagged.utf16.starts(with: replacement.utf16) else {
            return .replaced
        }
        guard let countBefore, let countAfter else { return .unclear }
        if countAfter - countBefore == replacement.utf16.count - span.length { return .replaced }
        return countAfter == countBefore ? .unchanged : .unclear
    }

    /// Reads back, and when the app accepted the text but shows no change yet,
    /// keeps looking for about 250 ms.
    static func settle(accepted: Bool, pause: () -> Void = { Thread.sleep(forTimeInterval: 0.025) },
                       look: () -> ReadBack) -> ReadBack {
        var result = look()
        guard accepted else { return result }
        for _ in 0..<10 where result == .unchanged {
            pause()
            result = look()
        }
        return result
    }

    /// Selects `span` and checks that the app did, so nothing else gets overwritten.
    private static func select(_ span: TextSpan, in element: AXUIElement) -> Bool {
        var range = CFRange(location: span.location, length: span.length)
        guard let wanted = AXValueCreate(.cfRange, &range),
              AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, wanted) == .success
        else { return false }
        for attempt in 0..<4 {
            // Web views apply the selection a moment later.
            if attempt > 0 { Thread.sleep(forTimeInterval: 0.025) }
            if self.span(element, kAXSelectedTextRangeAttribute) == span { return true }
        }
        return false
    }

    /// A paste lands wherever the keyboard is, so the field must still have it.
    private static func selectedOnly(_ field: FieldSnapshot, timeout: Float) -> ReplaceOutcome {
        let root = AXUIElementCreateApplication(field.pid)
        AXUIElementSetMessagingTimeout(root, timeout)
        guard let focused = element(root, kAXFocusedUIElementAttribute, timeout: timeout),
              CFEqual(focused, field.field.element)
        else { return .failed }
        return .selectedOnly
    }
}
