import Foundation

/// Built-in rules for which apps are checked, which get underlines, and which are blocked.
public enum WritingAppRules {
    /// Nothing is read from these, not even by the hotkey.
    public static let blocked: Set<String> = [
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.apple.keychainaccess",
        "com.apple.Passwords",
        "com.funmac.app",
        "com.funmac.app.dev",
    ]

    /// Copy-only: the panel offers Copy, not Replace, and there are no underlines.
    public static let terminals: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "dev.warp.Warp-Stable",
        "org.alacritty",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
    ]

    /// No underlines, but the panel works fully. Also matched by the prefix `prefixedCodeEditors`.
    public static let codeEditors: Set<String> = [
        "com.apple.dt.Xcode",
        "com.microsoft.VSCode",
        "dev.zed.Zed",
        "com.todesktop.230313mzl4w4u92",
        "com.sublimetext.4",
    ]

    static let prefixedCodeEditors = ["com.jetbrains."]

    /// Blocked wins over copy-only, which wins over full. A nil bundle ID is full access.
    public static func access(bundleID: String?) -> WritingAppAccess {
        guard let bundleID else { return .full }
        if contains(blocked, bundleID) { return .blocked }
        if contains(terminals, bundleID) { return .copyOnly }
        return .full
    }

    /// True only when underlines are on, the app has full access, it is not a code editor,
    /// it is not excluded in the settings, and its bundle ID is known.
    public static func underlinesAllowed(bundleID: String?, settings: WritingSettings) -> Bool {
        guard settings.underlineAsYouType, let bundleID else { return false }
        guard access(bundleID: bundleID) == .full else { return false }
        if isCodeEditor(bundleID) { return false }
        return !settings.excludedBundleIDs.contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    private static func isCodeEditor(_ bundleID: String) -> Bool {
        if contains(codeEditors, bundleID) { return true }
        let lower = bundleID.lowercased()
        return prefixedCodeEditors.contains { lower.hasPrefix($0) }
    }

    /// Bundle IDs compare case-insensitively.
    private static func contains(_ set: Set<String>, _ bundleID: String) -> Bool {
        let lower = bundleID.lowercased()
        return set.contains { $0.lowercased() == lower }
    }
}
