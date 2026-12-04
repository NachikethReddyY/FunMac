import Foundation

@MainActor
public final class ModuleRegistry {
    private let defaults: UserDefaults
    private let enabledKey = "funmac.enabledModules"
    private let installedKey = "funmac.installedModules"
    private let context: ActionContext
    private var modules: [String: any FunModule] = [:]
    private var registrationOrder: [String] = []
    /// `funmac.installedModules` was absent at init. Modules registered while
    /// this is true are treated as freshly installed; removal persists.
    private let installedKeyWasAbsentAtInit: Bool

    public init(defaults: UserDefaults, context: ActionContext = AppActionContext()) {
        self.defaults = defaults
        self.context = context
        self.installedKeyWasAbsentAtInit = defaults.stringArray(forKey: installedKey) == nil
        migrateInstalledIfNeeded()
        installNewCatalogEntries()
    }

    public var all: [any FunModule] {
        registrationOrder.compactMap { modules[$0] }
    }

    /// The `ActionContext` handed to modules on `start`, for running actions.
    public var actionContext: ActionContext { context }

    // MARK: Register

    public func register(_ module: any FunModule) {
        guard modules[module.id] == nil else { return }
        modules[module.id] = module
        registrationOrder.append(module.id)

        // A module registered on a fresh install is installed automatically;
        // an explicitly removed module stays removed.
        if installedKeyWasAbsentAtInit && !isInstalled(module.id) {
            install(module.id)
        }

        if isInstalled(module.id),
           isEnabled(module.id) || (defaults.stringArray(forKey: enabledKey) == nil && module.enabledByDefault) {
            if !isEnabled(module.id) { defaults.set([module.id], forKey: enabledKey) }
            module.start(context: context)
        }
    }

    // MARK: Enabled

    /// A stored ID counts only while it names a catalog feature or a module
    /// registered in this run. Stale IDs, such as a removed feature's, are ignored.
    private func isKnown(_ id: String) -> Bool {
        modules[id] != nil || ModuleCatalog.entry(id: id) != nil
    }

    public func isEnabled(_ id: String) -> Bool {
        isKnown(id) && enabledIDs.contains(id)
    }

    /// Enabling requires the module to be installed; a no-op otherwise.
    public func setEnabled(_ id: String, _ on: Bool) {
        guard modules[id] != nil else { return }
        guard isInstalled(id) else { return }
        var ids = enabledIDs
        let wasEnabled = ids.contains(id)
        guard wasEnabled != on else { return }
        if on {
            ids.append(id)
            modules[id]?.start(context: context)
        } else {
            ids.removeAll { $0 == id }
            modules[id]?.stop()
        }
        defaults.set(ids, forKey: enabledKey)
    }

    private var enabledIDs: [String] {
        defaults.stringArray(forKey: enabledKey) ?? []
    }

    // MARK: Installed

    /// IDs stored under `funmac.installedModules`, unfiltered. Use `isInstalled`
    /// to ask about a feature: it ignores IDs that are not in the catalog.
    public var installedIDs: [String] {
        defaults.stringArray(forKey: installedKey) ?? []
    }

    public func isInstalled(_ id: String) -> Bool {
        isKnown(id) && installedIDs.contains(id)
    }

    /// Adds `id` to the installed list. Does not start the module.
    /// Keeps any per-module settings the module stored under its own keys.
    public func install(_ id: String) {
        var ids = installedIDs
        guard !ids.contains(id) else { return }
        ids.append(id)
        defaults.set(ids, forKey: installedKey)
    }

    /// Stops the module, clears its enabled state, and removes it from the
    /// installed list. Settings stored under the module's own keys are kept,
    /// so re-installing restores them.
    public func remove(_ id: String) {
        var ids = enabledIDs
        if ids.contains(id) {
            ids.removeAll { $0 == id }
            defaults.set(ids, forKey: enabledKey)
        }
        modules[id]?.stop()

        var installed = installedIDs
        installed.removeAll { $0 == id }
        defaults.set(installed, forKey: installedKey)
    }

    /// Erases every `UserDefaults` key under `funmac.<id>.`, the module's own
    /// settings. Does not change install or enabled state; `remove` first.
    public func deleteData(_ id: String) {
        let prefix = "funmac.\(id)."
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: Migration

    /// One-time migration for existing users: when `funmac.installedModules`
    /// is absent, install every currently enabled module plus every catalog
    /// module with `enabledByDefault`.
    /// Catalog IDs that existed before `knownCatalogKey` was introduced.
    private static let originalCatalogIDs = ["poke", "hyper"]
    private let knownCatalogKey = "funmac.knownCatalogIDs"

    /// Installs and enables catalog features added in an update. Existing
    /// installs never received them, because the first-install migration ran
    /// long before. Features already known, including ones the user removed,
    /// are left alone.
    private func installNewCatalogEntries() {
        let known = defaults.stringArray(forKey: knownCatalogKey) ?? Self.originalCatalogIDs
        if !known.contains(ModuleCatalog.lidFoldID) { migrateLidFold() }
        for entry in ModuleCatalog.all where !known.contains(entry.id) && entry.enabledByDefault {
            install(entry.id)
            var enabled = enabledIDs
            if !enabled.contains(entry.id) {
                enabled.append(entry.id)
                defaults.set(enabled, forKey: enabledKey)
            }
        }
        defaults.set(ModuleCatalog.all.map(\.id), forKey: knownCatalogKey)
    }

    private func migrateLidFold() {
        let oldAngleKey = "funmac.wallpaper.openAngle"
        let oldSwitchKey = "funmac.wallpaper.fold"
        if let angle = defaults.object(forKey: oldAngleKey), defaults.object(forKey: LidFoldModule.angleKey) == nil {
            defaults.set(angle, forKey: LidFoldModule.angleKey)
        }
        if defaults.bool(forKey: oldSwitchKey) {
            let id = ModuleCatalog.lidFoldID
            install(id)
            if isInstalled(ModuleCatalog.wallpaperID), isEnabled(ModuleCatalog.wallpaperID), !enabledIDs.contains(id) {
                defaults.set(enabledIDs + [id], forKey: enabledKey)
            }
        }
        defaults.removeObject(forKey: oldAngleKey)
        defaults.removeObject(forKey: oldSwitchKey)
    }

    private func migrateInstalledIfNeeded() {
        guard defaults.stringArray(forKey: installedKey) == nil else { return }
        var installed = enabledIDs
        for entry in ModuleCatalog.all where entry.enabledByDefault {
            if !installed.contains(entry.id) { installed.append(entry.id) }
        }
        defaults.set(installed, forKey: installedKey)
    }
}
