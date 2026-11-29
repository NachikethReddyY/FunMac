import Foundation

@MainActor
public final class ModuleRegistry {
    private let defaults: UserDefaults
    private let enabledKey = "funmac.enabledModules"
    private let context: ActionContext
    private var modules: [String: any FunModule] = [:]
    private var registrationOrder: [String] = []

    public init(defaults: UserDefaults, context: ActionContext = AppActionContext()) {
        self.defaults = defaults
        self.context = context
    }

    public var all: [any FunModule] {
        registrationOrder.compactMap { modules[$0] }
    }

    public func register(_ module: any FunModule) {
        guard modules[module.id] == nil else { return }
        modules[module.id] = module
        registrationOrder.append(module.id)
        if isEnabled(module.id) || (defaults.stringArray(forKey: enabledKey) == nil && module.enabledByDefault) {
            if !isEnabled(module.id) { defaults.set([module.id], forKey: enabledKey) }
            module.start(context: context)
        }
    }

    public func isEnabled(_ id: String) -> Bool {
        enabledIDs.contains(id)
    }

    public func setEnabled(_ id: String, _ on: Bool) {
        guard modules[id] != nil else { return }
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
}
