import AppKit
import Foundation
import Observation

/// What GIF mode shows and does. Nothing leaves the Mac until `activate()`.
@MainActor
@Observable
final class GIFPanelModel {
    enum Phase: Equatable {
        case noKey, loading, loaded, empty
        case failed(GIFError)
    }

    static let maxPasteBytes = 15 << 20

    /// Set by the panel only while GIF mode is showing.
    var query = "" {
        didSet { if query != oldValue { queryChanged() } }
    }
    var columns = 4 {
        didSet { if columns != oldValue { selection.relayout(sectionCounts: [items.count], columns: columns) } }
    }
    private(set) var items: [GIFItem] = []
    private(set) var phase: Phase = .loading
    private(set) var selection = EmojiGridSelection(sectionCounts: [0], columns: 4)
    /// True while the GIF to paste or copy is downloading.
    private(set) var isPreparing = false
    /// Why the last paste or copy did not happen.
    private(set) var notice: String?
    /// True when the next page could not be loaded.
    private(set) var pageFailed = false

    @ObservationIgnored let loader: GIFMediaLoader
    @ObservationIgnored private let makeProvider: () -> (any GIFProviding)?
    @ObservationIgnored private let paster: any GIFPasting
    @ObservationIgnored private let close: () -> Void
    @ObservationIgnored private let report: @MainActor (String) -> Void
    @ObservationIgnored private let deactivateApp: @MainActor () -> Void
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private let pasteDelay: Duration
    @ObservationIgnored private let maxItems: Int

    @ObservationIgnored private var provider: (any GIFProviding)?
    @ObservationIgnored private var isActive = false
    /// The query whose answer is held in `items`, and what that answer was.
    @ObservationIgnored private var settled: (query: String, phase: Phase)?
    @ObservationIgnored private var loadingQuery: String?
    @ObservationIgnored private var nextPage: Int?
    /// Answers from an earlier generation are dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var pageTask: Task<Void, Never>?
    @ObservationIgnored private var prepareTask: Task<Void, Never>?

    init(
        makeProvider: @escaping () -> (any GIFProviding)?,
        loader: GIFMediaLoader,
        paster: any GIFPasting,
        close: @escaping () -> Void,
        report: @escaping @MainActor (String) -> Void = GIFPanelModel.showPasteFailure,
        deactivateApp: @escaping @MainActor () -> Void = { NSApplication.shared.deactivate() },
        debounce: Duration = .milliseconds(350),
        pasteDelay: Duration = .milliseconds(150),
        maxItems: Int = 150
    ) {
        self.makeProvider = makeProvider
        self.loader = loader
        self.paster = paster
        self.close = close
        self.report = report
        self.deactivateApp = deactivateApp
        self.debounce = debounce
        self.pasteDelay = pasteDelay
        self.maxItems = maxItems
    }

    var searchPlaceholder: String { provider?.searchPlaceholder ?? "Search KLIPY" }
    var attribution: String { provider?.attribution ?? "Powered by KLIPY" }

    /// Nil while a newer answer is on its way, so Return never pastes a result
    /// of an earlier query.
    var selected: GIFItem? {
        phase == .loaded && items.indices.contains(selection.index) ? items[selection.index] : nil
    }

    static func message(for error: GIFError) -> String {
        switch error {
        case .invalidKey: "KLIPY didn't accept the key."
        case .rateLimited: "The free test key allows 100 searches an hour. Try again later."
        case .offline: "You're offline."
        case .server, .badResponse: "KLIPY couldn't load GIFs."
        }
    }

    // MARK: Showing

    /// GIF mode is on screen. The first time, this reads the key.
    func activate() {
        isActive = true
        if provider == nil { provider = makeProvider() }
        guard provider != nil else {
            phase = .noKey
            return
        }
        refresh(after: .zero)
    }

    /// GIF mode is hidden. Results are kept; work in progress stops.
    func deactivate() {
        isActive = false
        stopWork()
    }

    /// The panel is closing.
    func cancel() {
        deactivate()
        let loader = loader
        Task { await loader.purge() }
    }

    func retry() {
        guard isActive, provider != nil else { return }
        if case .failed = phase {
            settled = nil
            load(trimmedQuery, after: .zero)
        } else if pageFailed {
            pageFailed = false
            loadNextPage()
        }
    }

    func itemAppeared(at index: Int) {
        guard index >= items.count - max(6, columns * 2) else { return }
        loadNextPage()
    }

    // MARK: Commands

    func select(index: Int) {
        selection.select(index: index)
    }

    /// False when the command is left to the panel.
    @discardableResult
    func perform(_ command: EmojiKeyCommand) -> Bool {
        switch command {
        case .move(let direction): selection.move(direction)
        case .paste: if let selected { perform(.paste, on: selected) }
        case .copy: if let selected { perform(.copyGIF, on: selected) }
        case .copyName: if let selected { perform(.copyLink, on: selected) }
        // There are no categories or suggestions here.
        case .cycleCategory, .suggest: break
        case .escape:
            guard isPreparing else { return false }
            cancelPreparing()
        case .showActions, .focusSearch, .showMode: return false
        }
        return true
    }

    func perform(_ action: GIFAction, on item: GIFItem) {
        switch action {
        case .paste: prepare(item) { [weak self] data in self?.paste(data, named: item.title) }
        case .copyGIF:
            prepare(item) { [weak self] data in
                guard let self else { return }
                paster.copy(data, named: item.title)
                close()
            }
        case .copyLink:
            cancelPreparing()
            paster.copyLink(item.full.url)
            close()
        }
    }

    func cancelPreparing() {
        prepareTask?.cancel()
        prepareTask = nil
        isPreparing = false
    }

    // MARK: Searching

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func queryChanged() {
        cancelPreparing()
        notice = nil
        guard isActive, provider != nil else { return }
        refresh(after: debounce)
    }

    private func refresh(after delay: Duration) {
        let wanted = trimmedQuery
        if let settled, settled.query == wanted {
            stopLoading()
            phase = settled.phase
        } else if loadTask == nil || loadingQuery != wanted {
            load(wanted, after: delay)
        }
    }

    private func load(_ text: String, after delay: Duration) {
        guard let provider else { return }
        stopLoading()
        pageTask?.cancel()
        pageTask = nil
        generation += 1
        let current = generation
        loadingQuery = text
        phase = .loading
        loadTask = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            let result: Result<GIFPage, any Error>
            do {
                result = .success(text.isEmpty
                    ? try await provider.trending(page: 1)
                    : try await provider.search(text, page: 1))
            } catch {
                result = .failure(error)
            }
            guard !Task.isCancelled, let self, self.generation == current else { return }
            self.install(result, for: text)
        }
    }

    private func install(_ result: Result<GIFPage, any Error>, for text: String) {
        loadTask = nil
        loadingQuery = nil
        pageFailed = false
        switch result {
        case .success(let page):
            items = []
            append(page.items)
            nextPage = page.nextPage
            phase = items.isEmpty ? .empty : .loaded
        case .failure(let error):
            items = []
            nextPage = nil
            phase = .failed(error as? GIFError ?? .badResponse)
        }
        selection = EmojiGridSelection(sectionCounts: [items.count], columns: columns)
        settled = (text, phase)
    }

    private func loadNextPage() {
        guard isActive, phase == .loaded, !pageFailed, pageTask == nil, items.count < maxItems,
              let provider, let page = nextPage, let text = settled?.query else { return }
        let current = generation
        pageTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let answer: GIFPage?
            do {
                answer = text.isEmpty
                    ? try await provider.trending(page: page)
                    : try await provider.search(text, page: page)
            } catch {
                answer = nil
            }
            guard !Task.isCancelled, let self, self.generation == current else { return }
            self.pageTask = nil
            guard let answer else {
                self.pageFailed = true
                return
            }
            self.nextPage = answer.nextPage
            self.append(answer.items)
            self.selection.relayout(sectionCounts: [self.items.count], columns: self.columns)
        }
    }

    /// Adds items not already shown, up to the limit.
    private func append(_ more: [GIFItem]) {
        var seen = Set(items.map(\.id))
        let fresh = more.filter { seen.insert($0.id).inserted }
        items += fresh.prefix(max(0, maxItems - items.count))
    }

    private func stopLoading() {
        guard loadTask != nil else { return }
        loadTask?.cancel()
        loadTask = nil
        loadingQuery = nil
        generation += 1
    }

    private func stopWork() {
        cancelPreparing()
        stopLoading()
        pageTask?.cancel()
        pageTask = nil
        notice = nil
    }

    // MARK: Pasting

    /// Downloads the full GIF while the panel stays open, then hands it on.
    private func prepare(_ item: GIFItem, then finish: @escaping @MainActor (Data) -> Void) {
        guard !isPreparing else { return }
        isPreparing = true
        notice = nil
        let loader = loader
        prepareTask = Task { [weak self] in
            let result: Result<Data, any Error>
            do {
                result = .success(try await loader.data(for: item.full.url, maxBytes: Self.maxPasteBytes))
            } catch {
                result = .failure(error)
            }
            guard !Task.isCancelled, let self else { return }
            // Cleared first: closing the panel must not cancel what follows.
            self.prepareTask = nil
            self.isPreparing = false
            switch result {
            case .success(let data) where SystemGIFPaster.isGIF(data): finish(data)
            case .failure(GIFError.offline), .failure(is URLError):
                self.notice = "Couldn't download the GIF. Check your connection."
            default: self.notice = "Couldn't download the GIF."
            }
        }
    }

    /// The panel releases this model as it closes, so the rest holds only what
    /// it needs.
    private func paste(_ gif: Data, named title: String) {
        let paster = paster, report = report, delay = pasteDelay
        close()
        deactivateApp()
        Task { @MainActor in
            // The previous app needs the focus back before ⌘V.
            try? await Task.sleep(for: delay)
            if case .refused(let reason) = await paster.paste(gif, named: title) { report(reason) }
        }
    }

    static func showPasteFailure(_ reason: String) {
        let alert = NSAlert()
        alert.messageText = "The GIF Was Not Pasted"
        alert.informativeText = reason
        NSApplication.shared.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
