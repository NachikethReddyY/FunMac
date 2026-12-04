import Carbon
import Foundation
import SwiftUI

@MainActor
public final class EmojiModule: FunModule {
    public static let moduleID = "emoji"
    public static let openActionID = "emoji.open"
    public static let gifsActionID = "emoji.gifs"
    public static let suggestionsKey = "funmac.emoji.suggestions"
    public static let defaultShortcut = KeyCombo(keyCode: 47, modifiers: UInt32(controlKey | optionKey))
    public static let defaultGIFShortcut = KeyCombo(keyCode: 43, modifiers: UInt32(controlKey | optionKey))

    public let id = EmojiModule.moduleID
    public let name = "Emoji & Symbols"
    public let symbol = "face.smiling"
    public let summary = "Search emoji and symbols by name and paste them into any app. Apple Intelligence suggests one when nothing matches. GIFs come from KLIPY with your own free key."
    public let category: ModuleCategory = .keyboard
    public let enabledByDefault = false

    public var actions: [FunAction] {
        [FunAction(id: Self.openActionID, title: "Search Emoji & Symbols", symbol: symbol,
                   defaultShortcut: Self.defaultShortcut) { [weak self] _ in self?.open(.emoji) },
         FunAction(id: Self.gifsActionID, title: "Search GIFs",
                   symbol: "photo.stack", defaultShortcut: Self.defaultGIFShortcut) { [weak self] _ in self?.open(.gifs) }]
    }

    private let defaults: UserDefaults
    private let inserter: any TextInserting
    private let suggester: (any EmojiSuggesting)?
    private let frequency: EmojiFrequencyStore
    private let panel = EmojiPanelController()
    /// Outlives the panel, which closes before its paste has finished.
    private let gifPaster: SystemGIFPaster
    private var loadTask: Task<Void, Never>?
    private var engine: EmojiSearchEngine?
    private var started = false

    public convenience init(
        defaults: UserDefaults = .standard,
        inserter: TextInserting? = nil,
        suggester: (any EmojiSuggesting)? = EmojiSuggestions.makeDefault()
    ) {
        self.init(defaults: defaults, inserter: inserter, suggester: suggester, gifPaster: SystemGIFPaster())
    }

    init(
        defaults: UserDefaults,
        inserter: (any TextInserting)?,
        suggester: (any EmojiSuggesting)?,
        gifPaster: SystemGIFPaster
    ) {
        self.gifPaster = gifPaster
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
        gifPaster.clearTemporaryFiles()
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
        gifPaster.clearTemporaryFiles()
    }

    private func open(_ mode: PickerMode) {
        guard started else { return }
        Task { [weak self] in await self?.openWhenReady(mode) }
    }

    private func openWhenReady(_ mode: PickerMode) async {
        if engine == nil, let loadTask { await loadTask.value }
        guard started, let engine else { return }
        panel.show(
            engine: engine,
            frequency: frequency,
            suggester: suggester,
            suggestionsEnabled: { [defaults] in
                defaults.object(forKey: Self.suggestionsKey) as? Bool ?? true
            },
            inserter: inserter,
            makeGIFProvider: { [defaults] in
                let keys = GIFKeyStore(defaults: defaults)
                guard keys.hasKey, let key = try? keys.readKey() else { return nil }
                return KlipyGIFProvider(key: key)
            },
            gifPaster: gifPaster,
            mode: mode
        )
    }
}
