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
            }
        }, onClick: { [weak self] point in
            MainActor.assumeIsolated {
                self?.engine?.handleClick(at: point)
            }
        })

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
        guard let engine else { return }
        if engine.isMonitoring {
            presentation?.disable()
            engine.stop()
        } else {
            engine.start()
        }
    }

    private func togglePresentation() {
        guard let context, let engine, let presentation else { return }
        if presentation.isEnabled {
            presentation.disable()
            return
        }
        guard hotkeyTokens.contains(where: { $0.combo == Self.presentationShortcut }) else { return }

        do {
            try presentation.enable()
            presentationError = nil
            engine.start()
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
        } catch PresentationError.accessibilityNotGranted {
            presentationError = "Enable FunMac in System Settings → Privacy & Security → Accessibility to use Presentation Mode."
        } catch {
            presentationError = "Could not start Presentation Mode."
        }
    }
}
