import AppKit
import SwiftUI

/// Shows an action's shortcut and records a new one. Click, then press a
/// combo with ⌘, ⌃ or ⌥. Esc cancels. A bare key is refused with a hint.
/// Conflicts are shown under the field with the owner's name.
public struct ShortcutRecorderView: View {
    private let combo: KeyCombo?
    private let conflictOwner: String?
    private let hyper: HyperKeySettings
    private let onRecord: (KeyCombo) -> Void

    /// - Parameter hyper: Hyper Key settings. A chord that Hyper sends is shown as ✦.
    public init(
        combo: KeyCombo?,
        conflictOwner: String?,
        hyper: HyperKeySettings = HyperKeySettings(),
        onRecord: @escaping (KeyCombo) -> Void
    ) {
        self.combo = combo
        self.conflictOwner = conflictOwner
        self.hyper = hyper
        self.onRecord = onRecord
    }

    public var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            ShortcutCaptureField(combo: combo, hyper: hyper, onRecord: onRecord)
                .frame(width: 130, height: 24)
                .help("Click, then press a shortcut. Esc cancels.")
            if let conflictOwner {
                Text("In use by \(conflictOwner)")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .accessibilityLabel("Shortcut")
        .accessibilityValue(combo.map { HyperChord.label(ShortcutCapture.displayString(for: $0), settings: hyper) } ?? "None")
    }
}

/// AppKit key capture. SwiftUI has no keyCode, and `KeyCombo` needs one.
struct ShortcutCaptureField: NSViewRepresentable {
    let combo: KeyCombo?
    let hyper: HyperKeySettings
    let onRecord: (KeyCombo) -> Void

    func makeNSView(context: Context) -> ShortcutCaptureNSView {
        ShortcutCaptureNSView()
    }

    func updateNSView(_ view: ShortcutCaptureNSView, context: Context) {
        view.combo = combo
        view.hyper = hyper
        view.onRecord = onRecord
    }
}

@MainActor
final class ShortcutCaptureNSView: NSView {
    var combo: KeyCombo? {
        didSet { needsDisplay = true }
    }
    var hyper = HyperKeySettings() {
        didSet { needsDisplay = true }
    }
    var onRecord: ((KeyCombo) -> Void)?

    private var isRecording = false {
        didSet {
            if !isRecording { hint = nil }
            needsDisplay = true
        }
    }
    private var hint: String? {
        didSet { needsDisplay = true }
    }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { "Record shortcut" }
    override func accessibilityValue() -> Any? {
        combo.map { HyperChord.label(ShortcutCapture.displayString(for: $0), settings: hyper) } ?? "None"
    }
    override func accessibilityPerformPress() -> Bool {
        isRecording = true
        return window?.makeFirstResponder(self) ?? false
    }

    override func mouseDown(with event: NSEvent) {
        isRecording = true
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            // Space or Return on the focused field starts recording.
            if event.keyCode == 49 || event.keyCode == 36 {
                isRecording = true
            } else {
                super.keyDown(with: event)
            }
            return
        }
        let flags = event.modifierFlags
        let result = ShortcutCapture.capture(
            keyCode: event.keyCode,
            command: flags.contains(.command),
            option: flags.contains(.option),
            control: flags.contains(.control),
            shift: flags.contains(.shift)
        )
        switch result {
        case .combo(let recorded):
            isRecording = false
            onRecord?(recorded)
        case .cancelled:
            isRecording = false
        case .rejected:
            hint = "Add ⌘, ⌃ or ⌥"
        }
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        return super.resignFirstResponder()
    }

    override func draw(_ dirtyRect: NSRect) {
        let bounds = self.bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = isRecording ? 2 : 1
        path.stroke()

        let text: String
        let color: NSColor
        if let hint {
            text = hint
            color = .systemRed
        } else if isRecording {
            text = "Type Shortcut…"
            color = .secondaryLabelColor
        } else if let combo {
            text = HyperChord.label(ShortcutCapture.displayString(for: combo), settings: hyper)
            color = .labelColor
        } else {
            text = "Record Shortcut"
            color = .secondaryLabelColor
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize(for: .regular)),
            .foregroundColor: color,
        ]
        let size = text.size(withAttributes: attributes)
        let origin = NSPoint(x: (self.bounds.width - size.width) / 2, y: (self.bounds.height - size.height) / 2)
        text.draw(at: origin, withAttributes: attributes)
    }
}
