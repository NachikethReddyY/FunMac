import Carbon
import Foundation
import SwiftUI

@MainActor
public final class EmojiModule: FunModule {
    public static let moduleID = "emoji"
    public static let openActionID = "emoji.open"
    public static let suggestionsKey = "funmac.emoji.suggestions"
    public static let defaultShortcut = KeyCombo(keyCode: 47, modifiers: UInt32(controlKey | optionKey))

    public let id = EmojiModule.moduleID
    public let name = "Emoji & Symbols"
    public let symbol = "face.smiling"
    public let summary = "Search emoji and symbols by name and paste them into any app. Apple Intelligence suggests one when nothing matches."
    public let category: ModuleCategory = .keyboard
    public let enabledByDefault = false

    public var actions: [FunAction] {
        [FunAction(id: Self.openActionID, title: "Search Emoji & Symbols", symbol: symbol,
                   defaultShortcut: Self.defaultShortcut) { [weak self] _ in self?.open() }]
    }

    private let defaults: UserDefaults
    private let inserter: any TextInserting
    private let suggester: (any EmojiSuggesting)?
    private let frequency: EmojiFrequencyStore
    private let panel = EmojiPanelController()
    private var loadTask: Task<Void, Never>?
    private var engine: EmojiSearchEngine?
    private var started = false

    public init(
        defaults: UserDefaults = .standard,
        inserter: TextInserting? = nil,
        suggester: (any EmojiSuggesting)? = EmojiSuggestions.makeDefault()
    ) {
        self.defaults = defaults
        self.inserter = inserter ?? SystemTextInserter()
        self.suggester = suggester
        frequency = EmojiFrequencyStore(defaults: defaults)
    }

    public var settingsView: AnyView {
        AnyView(EmojiSettingsView(defaults: defaults, frequency: frequency))
    }

    public func start(context: ActionContext) {
        guard !started else { return }
        started = true
        loadTask = Task { [weak self] in
            let catalog = await EmojiCatalog.load()
            guard !Task.isCancelled, let self else { return }
            self.engine = EmojiSearchEngine(catalog: catalog)
            self.loadTask = nil
        }
    }

    public func stop() {
        started = false
        loadTask?.cancel()
        loadTask = nil
        engine = nil
        panel.close()
    }

    private func open() {
        guard started else { return }
        Task { [weak self] in await self?.openWhenReady() }
    }

    private func openWhenReady() async {
        if engine == nil, let loadTask { await loadTask.value }
        guard started, let engine else { return }
        panel.show(
            engine: engine,
            frequency: frequency,
            suggester: suggester,
            suggestionsEnabled: { [defaults] in
                defaults.object(forKey: Self.suggestionsKey) as? Bool ?? true
            },
            inserter: inserter
        )
    }
}
