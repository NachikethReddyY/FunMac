import Carbon
import OSLog

@MainActor
public final class HotkeyService: HotkeyServing {
    private struct Registration {
        let id: UInt32
        let ref: EventHotKeyRef
    }

    private static let signature: OSType = 0x46756E4D // 'FunM'
    // Carbon dispatches on the application target, so IDs must be distinct
    // even if the application creates more than one service.
    private static var nextID: UInt32 = 0
    private let registry = HotkeyRegistry()
    private let logger = Logger(subsystem: "com.funmac.app", category: "Hotkeys")
    private var eventHandler: EventHandlerRef?
    private var registrations: [HotkeyToken: Registration] = [:]
    private var handlers: [UInt32: () -> Void] = [:]

    public init() {}

    isolated deinit {
        if let eventHandler {
            RemoveEventHandler(eventHandler)
        }
        for registration in registrations.values {
            UnregisterEventHotKey(registration.ref)
        }
    }

    public func register(
        _ combo: KeyCombo,
        owner: String,
        handler: @escaping () -> Void
    ) throws -> HotkeyToken {
        let token = try registry.claim(combo, owner: owner)
        do {
            try installHandlerIfNeeded()
            Self.nextID += 1
            let id = Self.nextID
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                combo.keyCode,
                combo.modifiers,
                EventHotKeyID(signature: Self.signature, id: id),
                GetApplicationEventTarget(),
                OptionBits(kEventHotKeyNoOptions),
                &ref
            )
            guard status == noErr else { throw HotkeyError.systemRejected(status) }
            guard let ref else { throw HotkeyError.systemRejected(OSStatus(paramErr)) }
            registrations[token] = Registration(id: id, ref: ref)
            handlers[id] = handler
            return token
        } catch {
            registry.release(token)
            throw error
        }
    }

    public func unregister(_ token: HotkeyToken) {
        guard let registration = registrations[token] else { return }
        defer { handlers.removeValue(forKey: registration.id) }
        let status = UnregisterEventHotKey(registration.ref)
        guard status == noErr else {
            // Keep the claim so the caller can retry without losing the Carbon ref.
            logger.error("UnregisterEventHotKey failed with status \(status)")
            return
        }
        registrations.removeValue(forKey: token)
        registry.release(token)
    }

    /// Claims `combo` for `owner` in the shared registry without registering it
    /// with Carbon. For chords that another feature dispatches itself, such as
    /// Hyper Key bindings. Conflicts with Carbon hotkeys are reported the same way.
    public func reserve(_ combo: KeyCombo, owner: String) throws -> HotkeyToken {
        try registry.claim(combo, owner: owner)
    }

    /// Releases a claim made by `reserve`.
    public func releaseReservation(_ token: HotkeyToken) {
        registry.release(token)
    }

    private func installHandlerIfNeeded() throws {
        guard eventHandler == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotkeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &hotkeyID
                )
                guard status == noErr else { return status }

                // Carbon delivers application-target hotkey events on the main run loop.
                return MainActor.assumeIsolated {
                    let service = Unmanaged<HotkeyService>.fromOpaque(userData).takeUnretainedValue()
                    guard hotkeyID.signature == HotkeyService.signature,
                          let handler = service.handlers[hotkeyID.id] else {
                        return OSStatus(eventNotHandledErr)
                    }
                    handler()
                    return noErr
                }
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
        guard status == noErr else { throw HotkeyError.systemRejected(status) }
    }
}
