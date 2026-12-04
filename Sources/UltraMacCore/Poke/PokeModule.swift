import ApplicationServices
import Carbon
import Observation
import SwiftUI

@MainActor
@Observable
public final class PokeModule: FunModule {
    public let id = "poke"
    public let name = "Poke"
    public let symbol = "hand.point.up.left.fill"
    public var enabledByDefault: Bool { true }
    public var category: ModuleCategory { .pointer }

    private static let modifiers = UInt32(controlKey | optionKey)
    /// Defaults only. The hub registers and rebinds both actions, so the live
    /// shortcut is whatever the user set in the Features page.
    private static let toggleShortcut = KeyCombo(keyCode: 35, modifiers: modifiers)
    private static let presentationShortcut = KeyCombo(keyCode: 17, modifiers: modifiers)
    static let toggleActionID = "poke.toggle"
    static let presentationActionID = "poke.presentation"
    static let presentationBadgeID = "funmac.poke.presentation-badge"

    private let defaults: UserDefaults
    private let tapper: EventTapping
    private let trusted: () -> Bool
    private let playSound: @MainActor (PokeSettings) -> Void
    private let cursorHider: CursorHiding?
    private var context: ActionContext?
    /// The hub's shortcut lookup, kept after `stop` so the panel can still show
    /// the current bindings while Poke is off.
    private var shortcutQuery: ShortcutQuery?
    private var engine: PokeEngine?
    private var presentation: PresentationMode?

    public var settings: PokeSettings {
        didSet {
            settings.save(to: defaults)
            if settings.soundChoice != oldValue.soundChoice ||
                settings.customSoundFile != oldValue.customSoundFile ||
                (PokeSound.shouldPlay(settings: settings) && !PokeSound.shouldPlay(settings: oldValue)) {
                PokeSound.preload(settings: settings)
            }
        }
    }
    public private(set) var presentationError: String?
    public private(set) var isPokeRunning = false
    public private(set) var isPresentationActive = false

    /// Whether Poke is switched on as a feature, so its controls work.
    var isAvailable: Bool { context != nil }

    /// Shown when a Poke shortcut is set but the hub could not register it.
    public var hotkeyError: String? {
        guard let context else { return nil }
        var errors: [String] = []
        for action in actions {
            guard let state = context.shortcuts.shortcut(moduleID: id, actionID: action.id),
                  let combo = state.combo, !state.isBound else { continue }
            errors.append("Could not register \(label(for: combo)) for \(action.title).")
        }
        return errors.isEmpty ? nil : errors.joined(separator: "\n")
    }

    public convenience init(defaults: UserDefaults = .standard, cursorHider: CursorHiding = SystemCursorHider()) {
        self.init(
            defaults: defaults, tapper: CGEventTapper(), trusted: { AXIsProcessTrusted() }, cursorHider: cursorHider
        )
        PokeSound.preload(settings: settings)
    }

    init(
        defaults: UserDefaults,
        tapper: EventTapping,
        trusted: @escaping () -> Bool,
        playSound: @escaping @MainActor (PokeSettings) -> Void = PokeSound.play,
        cursorHider: CursorHiding? = nil
    ) {
        self.defaults = defaults
        self.tapper = tapper
        self.trusted = trusted
        self.playSound = playSound
        self.cursorHider = cursorHider
        settings = PokeSettings.load(from: defaults)
    }

    public var actions: [FunAction] {
        [
            FunAction(id: Self.toggleActionID, title: "Toggle Poke", symbol: symbol,
                      defaultShortcut: Self.toggleShortcut) {
                [weak self] _ in self?.toggleEngine()
            },
            FunAction(id: Self.presentationActionID, title: "Presentation Mode", symbol: "rectangle.inset.filled",
                      defaultShortcut: Self.presentationShortcut) {
                [weak self] _ in self?.togglePresentation()
            },
        ]
    }

    public var settingsView: AnyView? {
        AnyView(PokeModuleSettings(poke: self))
    }

    /// The action's current shortcut as text, or `nil` when it is unbound. Reads
    /// the hub's binding, so it follows a rebind even while Poke is off.
    public func shortcutLabel(actionID: String) -> String? {
        let combo: KeyCombo?
        if let state = shortcutQuery?.shortcut(moduleID: id, actionID: actionID) {
            combo = state.combo
        } else {
            combo = actions.first { $0.id == actionID }?.defaultShortcut
        }
        return combo.map { label(for: $0) }
    }

    /// Hotkeys are not registered here. The hub registers both actions when
    /// Poke is enabled, releases them when it is disabled or removed, and
    /// rebinds them on change.
    public func start(context: ActionContext) {
        guard self.context == nil else { return }
        self.context = context
        shortcutQuery = context.shortcuts
        engine = PokeEngine(overlays: context.overlays, settings: { [weak self] in
            self?.settings ?? PokeSettings()
        }, cursorHider: cursorHider, onClick: { [weak self] in
            guard let self, PokeSound.shouldPlay(settings: settings) else { return }
            playSound(settings)
        })
        presentation = PresentationMode(tapper: tapper, trusted: trusted, onDisable: { [weak self] in
            MainActor.assumeIsolated {
                self?.context?.overlays.hide(id: Self.presentationBadgeID)
                self?.isPresentationActive = false
            }
        }, onClick: { [weak self] point in
            MainActor.assumeIsolated {
                self?.engine?.handleClick(at: point)
            }
        })
        isPokeRunning = false
        isPresentationActive = false
    }

    public func stop() {
        presentation?.disable()
        presentation = nil
        isPokeRunning = false
        isPresentationActive = false
        if let engine, engine.isMonitoring {
            engine.stop()
        }
        engine = nil
        context = nil
        presentationError = nil
    }

    private func toggleEngine() {
        guard engine != nil else { presentationError = "Poke is unavailable until the module is enabled."; return }
        guard let engine else { return }
        if engine.isMonitoring {
            presentation?.disable()
            isPresentationActive = false
            engine.stop()
            isPokeRunning = false
        } else {
            engine.start()
            isPokeRunning = true
        }
    }

    public func togglePoke() { toggleEngine() }
    public func setPresentation(_ enabled: Bool) {
        if enabled { enablePresentation() } else { presentation?.disable(); isPresentationActive = false }
    }
    public func setPokeRunning(_ enabled: Bool) {
        if enabled != isPokeRunning { toggleEngine() }
    }

    private func togglePresentation() {
        guard engine != nil, let presentation else { presentationError = "Enable the Poke module to use Presentation Mode."; return }
        if presentation.isEnabled {
            presentation.disable()
            isPresentationActive = false
            return
        }
        enablePresentation()
    }

    private func enablePresentation() {
        guard let context, let engine, let presentation else { presentationError = "Enable the Poke module to use Presentation Mode."; return }
        // The exit is the Presentation Mode hotkey the hub holds. Without a live
        // registration nothing could turn the mode off, so refuse to start.
        let exit = context.shortcuts.shortcut(moduleID: id, actionID: Self.presentationActionID)
        guard let combo = exit?.combo, exit?.isBound == true else {
            presentationError = exitUnavailableMessage(exit)
            showPresentationError()
            return
        }
        let exitLabel = label(for: combo)

        do {
            context.overlays.show(id: Self.presentationBadgeID, level: .aboveApps) { screen in
                Text("Presentation Mode: \(exitLabel) to exit")
                    .font(.callout)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 48)
                    .padding(.trailing, 16)
                    .frame(width: screen.frame.width, height: screen.frame.height, alignment: .topTrailing)
            }
            try presentation.enable()
            engine.start()
            isPokeRunning = true
            isPresentationActive = true
            presentationError = nil
        } catch PresentationError.accessibilityNotGranted {
            presentationError = "Enable Ultra Mac in System Settings → Privacy & Security → Accessibility to use Presentation Mode."
        } catch {
            presentationError = "Could not start Presentation Mode. Check Accessibility permission and try again."
        }
        if presentationError != nil { context.overlays.hide(id: Self.presentationBadgeID); showPresentationError() }
    }

    /// Why Presentation Mode cannot start, naming the current exit shortcut.
    private func exitUnavailableMessage(_ exit: ActionShortcut?) -> String {
        guard let exit else { return "Presentation Mode exit shortcut is unavailable." }
        guard let combo = exit.combo else {
            return "Presentation Mode has no exit shortcut. Set one for Presentation Mode to use it."
        }
        return "Presentation Mode exit shortcut \(label(for: combo)) is unavailable."
    }

    /// A combo as shown in labels, with the Hyper glyph when that setting is on.
    private func label(for combo: KeyCombo) -> String {
        HyperChord.label(ShortcutCapture.displayString(for: combo), settings: HyperKeySettings.load(from: defaults))
    }

    private func showPresentationError() {
        guard let context, let message = presentationError else { return }
        context.overlays.show(id: "funmac.poke.presentation-error", level: .aboveApps) { _ in
            Text(message).font(.callout).padding(12).background(.regularMaterial, in: Capsule())
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.context?.overlays.hide(id: "funmac.poke.presentation-error") }
    }
}

/// Poke's switches, any problem, and its look and sound.
private struct PokeModuleSettings: View {
    let poke: PokeModule

    var body: some View {
        Section {
            Toggle("Show the poke pointer", isOn: Binding(get: { poke.isPokeRunning }, set: { poke.setPokeRunning($0) }))
                .disabled(!poke.isAvailable)
            Toggle("Presentation Mode", isOn: Binding(
                get: { poke.isPresentationActive }, set: { poke.setPresentation($0) }
            ))
            .disabled(!poke.isAvailable)
            if let message = poke.presentationError ?? poke.hotkeyError {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Controls")
        } footer: {
            Text("Presentation Mode turns your clicks into pokes, so nothing underneath is clicked.")
        }
        PokeSettingsView(settings: Binding(get: { poke.settings }, set: { poke.settings = $0 }))
    }
}
