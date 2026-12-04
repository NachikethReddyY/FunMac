import AppKit
import ApplicationServices
import SwiftUI

@MainActor
final class EmojiPanelController: NSObject, NSWindowDelegate {
    static let frameName = "UltraMacEmoji"
    static let defaultSize = NSSize(width: 640, height: 460)
    static let minimumSize = NSSize(width: 480, height: 360)

    private var panel: KeyablePanel?
    private var keyMonitor: Any?
    private weak var hostingView: NSView?
    private var model: EmojiPanelModel?

    func show(
        engine: EmojiSearchEngine,
        frequency: EmojiFrequencyStore,
        suggester: (any EmojiSuggesting)?,
        suggestionsEnabled: @escaping () -> Bool,
        inserter: any TextInserting,
        makeGIFProvider: @escaping () -> (any GIFProviding)?,
        gifPaster: any GIFPasting,
        mode: PickerMode = .emoji
    ) {
        close()
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let gifs = GIFPanelModel(
            makeProvider: makeGIFProvider,
            loader: GIFMediaLoader(allows: { KlipyGIFProvider.isMediaURL($0) }),
            paster: gifPaster,
            close: { [weak self] in self?.close() }
        )
        let model = EmojiPanelModel(
            engine: engine,
            frequency: frequency,
            suggester: suggester,
            suggestionsEnabled: suggestionsEnabled,
            insert: { [weak self] record in self?.paste(record, with: inserter) },
            copy: { [weak self] string in
                inserter.copy(string)
                self?.close()
            },
            close: { [weak self] in self?.close() },
            gifs: gifs
        )
        self.model = model

        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: panel.frame.size))
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        let hosting = NSHostingView(rootView: EmojiPanelView(model: model))
        hosting.sizingOptions = []
        hosting.frame = background.bounds
        hosting.autoresizingMask = [.width, .height]
        background.addSubview(hosting)
        panel.contentView = background
        hostingView = hosting
        model.showActions = { [weak hosting, weak model] in
            guard let hosting, let model else { return }
            let menu: NSMenu
            switch model.mode {
            case .emoji:
                guard let selected = model.selected else { return }
                menu = emojiActionsMenu(for: selected, model: model)
            case .gifs:
                guard let gifs = model.gifs, let selected = gifs.selected else { return }
                menu = gifActionsMenu(for: selected, model: gifs)
            }
            menu.popUp(positioning: nil, at: NSPoint(x: max(0, hosting.bounds.maxX - 240),
                                            y: hosting.isFlipped ? hosting.bounds.maxY - 36 : 36), in: hosting)
        }

        model.restoreCursor = { [weak hosting] in
            // After the click that asked for it has finished with the focus.
            Task { @MainActor in
                hosting.flatMap { Self.searchField(in: $0) }?.takeCursor(selectingAll: false)
            }
        }

        panel.centreOnPointerScreen(minimumSize: Self.minimumSize)
        installKeyMonitor(for: panel, model: model)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // Set once the panel is up: GIF mode may ask for the Keychain.
        model.mode = mode
        model.focusSearch()
    }

    func close() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
        model?.cancel()
        model = nil
        hostingView = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    func windowWillClose(_ notification: Notification) { close() }

    /// Someone who has moved on should not have a GIF pasted where they went.
    func windowDidResignKey(_ notification: Notification) { model?.gifs?.cancelPreparing() }

    private func makePanel() -> KeyablePanel {
        let panel = KeyablePanel(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.titled, .fullSizeContentView, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Emoji & Symbols"
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = true
        panel.minSize = Self.minimumSize
        panel.delegate = self
        panel.setFrameAutosaveName(Self.frameName)
        return panel
    }

    private func paste(_ record: EmojiRecord, with inserter: any TextInserting) {
        close()
        NSApp.deactivate()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            let outcome = await inserter.insert(
                record.character, expecting: nil, replacing: nil, method: .paste,
                smartSpacing: false, restoreClipboard: true
            )
            if case .refused = outcome {
                inserter.copy(record.character)
                if !AXIsProcessTrusted() { ClipboardPaster.systemRequestTrust() }
            }
        }
    }

    private func installKeyMonitor(for panel: NSPanel, model: EmojiPanelModel) {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak panel] event in
            nonisolated(unsafe) let pressed = event
            let used = MainActor.assumeIsolated {
                guard let panel, pressed.window === panel else { return false }
                return Self.handle(pressed, in: panel, model: model)
            }
            return used ? nil : event
        }
    }

    private static func handle(_ event: NSEvent, in panel: NSPanel, model: EmojiPanelModel) -> Bool {
        let editor = panel.firstResponder as? NSTextView
        if editor?.hasMarkedText() == true { return false }
        guard let command = EmojiKeyCommand(
            keyCode: event.keyCode,
            characters: event.charactersIgnoringModifiers,
            modifiers: event.modifierFlags
        ) else {
            if event.modifierFlags.isDisjoint(with: [.command, .control]), editor?.isFieldEditor != true {
                let field = panel.contentView.flatMap { searchField(in: $0) }
                field?.takeCursor(selectingAll: false)
            }
            return false
        }
        if command == .copy, let editor, editor.selectedRange().length > 0 { return false }
        model.perform(command)
        return true
    }

    private static func searchField(in view: NSView) -> PanelSearchField.Field? {
        if let field = view as? PanelSearchField.Field { return field }
        return view.subviews.lazy.compactMap { searchField(in: $0) }.first
    }
}
