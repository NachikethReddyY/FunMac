import AppKit
import SwiftUI

/// An AppKit search field that can be focused as soon as its panel opens.
struct PanelSearchField: NSViewRepresentable {
    let text: String
    let placeholder: String
    let onChange: @MainActor (String) -> Void
    let registerFocus: @MainActor (@escaping @MainActor () -> Void) -> Void
    /// Large text with no box or icons, for a panel whose header is the field.
    var plain = false

    final class Field: NSSearchField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.initialFirstResponder = self
            DispatchQueue.main.async { [weak self] in self?.takeCursor(selectingAll: false) }
        }

        /// Gives the field the keyboard, with the cursor at the end unless all
        /// text should be selected.
        func takeCursor(selectingAll: Bool) {
            guard let window else { return }
            if currentEditor() == nil { window.makeFirstResponder(self) }
            guard let editor = currentEditor() else { return }
            let length = (stringValue as NSString).length
            editor.selectedRange = selectingAll
                ? NSRange(location: 0, length: length)
                : NSRange(location: length, length: 0)
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var onChange: @MainActor (String) -> Void

        init(onChange: @escaping @MainActor (String) -> Void) {
            self.onChange = onChange
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            MainActor.assumeIsolated { onChange(field.stringValue) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onChange: onChange) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.placeholderString = placeholder
        field.setAccessibilityLabel(placeholder)
        field.delegate = context.coordinator
        field.sendsSearchStringImmediately = true
        if plain {
            field.isBezeled = false
            field.isBordered = false
            field.drawsBackground = false
            field.focusRingType = .none
            field.font = .systemFont(ofSize: 19)
            (field.cell as? NSSearchFieldCell)?.searchButtonCell = nil
            (field.cell as? NSSearchFieldCell)?.cancelButtonCell = nil
        }
        registerFocus { [weak field] in field?.takeCursor(selectingAll: true) }
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.onChange = onChange
        if field.placeholderString != placeholder {
            field.placeholderString = placeholder
            field.setAccessibilityLabel(placeholder)
        }
        if field.stringValue != text { field.stringValue = text }
    }
}
