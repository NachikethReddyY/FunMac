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

    private static let modifiers = UInt32(controlKey | optionKey)
    private static let toggleShortcut = KeyCombo(keyCode: 35, modifiers: modifiers)
    private static let presentationShortcut = KeyCombo(keyCode: 17, modifiers: modifiers)
    static let presentationBadgeID = "funmac.poke.presentation-badge"

    private let defaults: UserDefaults
    private let tapper: EventTapping
    private let trusted: () -> Bool
    private let playSound: @MainActor (PokeSettings) -> Void
    private let cursorHider: CursorHiding?
    private var context: ActionContext?
    private var engine: PokeEngine?
    private var presentation: PresentationMode?
    private var hotkeyTokens: [HotkeyToken] = []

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
    public private(set) var hotkeyError: String?
    public private(set) var presentationError: String?
    public private(set) var isPokeRunning = false
    public private(set) var isPresentationActive = false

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
            FunAction(id: "poke.toggle", title: "Toggle Poke", symbol: symbol, defaultShortcut: Self.toggleShortcut) {
                [weak self] _ in self?.toggleEngine()
            },
            FunAction(id: "poke.presentation", title: "Presentation Mode", symbol: "rectangle.inset.filled",
                      defaultShortcut: Self.presentationShortcut) {
                [weak self] _ in self?.togglePresentation()
            },
        ]
    }

    public var settingsView: AnyView? {
        AnyView(VStack {
            if let hotkeyError {
                Text(hotkeyError).foregroundStyle(.secondary)
            }
            if let presentationError {
                Text(presentationError).foregroundStyle(.secondary)
            }
            PokeSettingsView(settings: Binding(get: { self.settings }, set: { self.settings = $0 }))
        })
    }

    public func start(context: ActionContext) {
        guard self.context == nil else { return }
        self.context = context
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

        var errors: [String] = []
        for (action, label) in zip(actions, ["⌃⌥P", "⌃⌥T"]) {
            guard let shortcut = action.defaultShortcut else { continue }
            do {
                let token = try context.hotkeys.register(shortcut, owner: id) { [weak self] in
                    guard let context = self?.context else { return }
                    action.run(context)
                }
                hotkeyTokens.append(token)
            } catch {
                errors.append("Could not register \(label) for \(action.title).")
            }
        }
        hotkeyError = errors.isEmpty ? nil : errors.joined(separator: "\n")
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

        for token in hotkeyTokens {
            context?.hotkeys.unregister(token)
        }
        hotkeyTokens.removeAll()
        context = nil
        hotkeyError = nil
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
        guard hotkeyTokens.contains(where: { $0.combo == Self.presentationShortcut }) else { presentationError = "Presentation Mode exit shortcut ⌃⌥T is unavailable."; showPresentationError(); return }

        do {
            context.overlays.show(id: Self.presentationBadgeID, level: .aboveApps) { screen in
                Text("Presentation Mode: ⌃⌥T to exit")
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
            presentationError = "Enable FunMac in System Settings → Privacy & Security → Accessibility to use Presentation Mode."
        } catch {
            presentationError = "Could not start Presentation Mode. Check Accessibility permission and try again."
        }
        if presentationError != nil { context.overlays.hide(id: Self.presentationBadgeID); showPresentationError() }
    }

    private func showPresentationError() {
        guard let context, let message = presentationError else { return }
        context.overlays.show(id: "funmac.poke.presentation-error", level: .aboveApps) { _ in
            Text(message).font(.callout).padding(12).background(.regularMaterial, in: Capsule())
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.context?.overlays.hide(id: "funmac.poke.presentation-error") }
    }
}
