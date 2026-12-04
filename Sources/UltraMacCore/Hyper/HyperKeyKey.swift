import Foundation

/// A physical key the user can turn into the Hyper modifier.
///
/// The raw value is the stable name stored in `HyperKeySettings`, so renaming
/// a case here changes what older settings decode to.
public enum HyperKeyKey: String, CaseIterable, Codable, Sendable {
    case capsLock
    case leftControl
    case leftShift
    case leftOption
    case leftCommand
    case rightControl
    case rightShift
    case rightOption
    case rightCommand

    /// Name shown in Settings.
    public var displayName: String {
        switch self {
        case .capsLock: "Caps Lock"
        case .leftControl: "Left Control"
        case .leftShift: "Left Shift"
        case .leftOption: "Left Option"
        case .leftCommand: "Left Command"
        case .rightControl: "Right Control"
        case .rightShift: "Right Shift"
        case .rightOption: "Right Option"
        case .rightCommand: "Right Command"
        }
    }

    /// The HID usage (keyboard page 0x07) that `hidutil` remaps from.
    public var hidUsage: Int {
        switch self {
        case .capsLock: 0x700000039
        case .leftControl: 0x7000000E0
        case .leftShift: 0x7000000E1
        case .leftOption: 0x7000000E2
        case .leftCommand: 0x7000000E3
        case .rightControl: 0x7000000E4
        case .rightShift: 0x7000000E5
        case .rightOption: 0x7000000E6
        case .rightCommand: 0x7000000E7
        }
    }

    /// The macOS virtual key code the physical key has without the remap.
    /// Used to recognise the key in diagnostics; the tap itself sees `F19`.
    public var tapKeyCode: UInt16 {
        switch self {
        case .capsLock: 57
        case .leftControl: 59
        case .leftShift: 56
        case .leftOption: 58
        case .leftCommand: 55
        case .rightControl: 62
        case .rightShift: 60
        case .rightOption: 61
        case .rightCommand: 54
        }
    }

    /// Whether the key is a modifier today. Remapping it removes that role.
    public var isModifier: Bool {
        self != .capsLock
    }

    /// Short warning shown under the picker for this choice.
    public var caveat: String {
        switch self {
        case .capsLock:
            "Caps Lock stops toggling caps while it is Hyper."
        default:
            "\(displayName) stops working as a modifier while it is Hyper, so shortcuts that use it will not work."
        }
    }
}

/// The key `hidutil` remaps the chosen key to. The tap listens for this key.
public enum HyperKeyTrigger {
    /// HID usage of F19 (keyboard page), the target of the remap.
    public static let hidUsage = 0x70000006E
    /// macOS virtual key code of F19, as seen by the event tap.
    public static let keyCode: UInt16 = 80
}
