import AppKit
import SwiftUI

/// The system search field. AppKit rather than a SwiftUI `TextField`, so the
/// popup can give it the cursor at once and keystrokes are never lost.
struct ClipboardSearchField: NSViewRepresentable {
    let model: ClipboardPanelModel

    final class Field: NSSearchField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.initialFirstResponder = self
            DispatchQueue.main.async { [weak self] in self?.takeCursor(selectingAll: false) }
        }

        /// Gives the field the keyboard, with the cursor at the end unless
        /// everything should be selected.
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
        let model: ClipboardPanelModel

        init(model: ClipboardPanelModel) {
            self.model = model
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            MainActor.assumeIsolated { model.query = field.stringValue }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.placeholderString = "Search Clipboard"
        field.setAccessibilityLabel("Search Clipboard")
        field.delegate = context.coordinator
        field.sendsSearchStringImmediately = true
        model.focusSearch = { [weak field] in field?.takeCursor(selectingAll: true) }
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        if field.stringValue != model.query { field.stringValue = model.query }
    }
}
