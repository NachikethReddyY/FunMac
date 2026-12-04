import Foundation
import Observation

/// The background part of the optimiser. Owns one watcher per enabled folder, waits for each new file to
/// settle, applies the folder's rules, runs the pipeline off the main thread, and writes the ledger.
/// The UI reads `recent` and `notice`; it never touches the file system itself.
@MainActor
@Observable
public final class OptimiserService {
    /// Shared by the module (which starts and stops it) and the dashboard (which reads it).
    public static let shared = OptimiserService()

    /// Newest first. Capped for the UI; the full history is in the ledger file.
    public private(set) var recent: [SavingsRecord] = []
    /// A one-line message for the dashboard, such as a flood-guard notice. `nil` when there is nothing to show.
    public private(set) var notice: String?
    public private(set) var isRunning = false

    public let settings: OptimiserSettings
    private let ledger: LedgerStore
    private let pipeline: ImagePipeline
    private var watchers: [UUID: FolderWatcher] = [:]
    /// Arrival times of new files per rule, for the flood guard.
    private var burstArrivals: [UUID: [Date]] = [:]
    private var inFlight: Set<String> = []
    private let burstWindow: TimeInterval = 10

    public init(
        settings: OptimiserSettings = OptimiserSettings(),
        ledger: LedgerStore = LedgerStore(),
        router: EngineRouter = EngineRouter(engines: [PNGQuantEngine(), AppleImageEngine()])
    ) {
        self.settings = settings
        self.ledger = ledger
        self.pipeline = ImagePipeline(router: router)
        settings.onChange = { [weak self] in self?.reconcileWatchers() }
        Task { await self.loadRecent() }
    }

    // MARK: Lifecycle

    public func start() {
        isRunning = true
        reconcileWatchers()
    }

    public func stop() {
        isRunning = false
        for watcher in watchers.values { watcher.stop() }
        watchers.removeAll()
    }

    public func setPaused(_ paused: Bool) {
        settings.setPaused(paused)
    }

    /// Starts or stops watchers so they match the enabled rules and the pause switch.
    private func reconcileWatchers() {
        guard isRunning else { return }
        let wanted = settings.isPaused ? [] : settings.rules.filter(\.isEnabled)
        let wantedIDs = Set(wanted.map(\.id))
        for (id, watcher) in watchers where !wantedIDs.contains(id) {
            watcher.stop()
            watchers[id] = nil
        }
        for rule in wanted where watchers[rule.id] == nil {
            let ruleID = rule.id
            let watcher = FolderWatcher(folder: rule.folderPath) { [weak self] paths in
                Task { @MainActor in self?.handleNewFiles(paths, ruleID: ruleID) }
            }
            watcher.start()
            watchers[ruleID] = watcher
        }
    }

    // MARK: Files

    /// Processes every file already in a folder. Used by the explicit "Process existing" action.
    public func processExisting(ruleID: UUID) {
        guard let rule = settings.rule(id: ruleID) else { return }
        let folder = URL(fileURLWithPath: rule.folderPath)
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        var paths: [String] = []
        while let url = enumerator?.nextObject() as? URL {
            paths.append(url.path)
        }
        notice = "Processing \(paths.count) existing items in \(folder.lastPathComponent)."
        for path in paths { process(path: path, rule: rule, isBacklog: true) }
    }

    private func handleNewFiles(_ paths: [String], ruleID: UUID) {
        guard let rule = settings.rule(id: ruleID), rule.isEnabled, !settings.isPaused else { return }
        let now = Date()
        var arrivals = (burstArrivals[ruleID] ?? []).filter { now.timeIntervalSince($0) < burstWindow }
        for path in paths where !inFlight.contains(path) {
            arrivals.append(now)
            if arrivals.count > rule.maxFilesPerBurst {
                notice = "Too many files at once in \(URL(fileURLWithPath: rule.folderPath).lastPathComponent). Skipped the rest of this burst."
                continue
            }
            process(path: path, rule: rule, isBacklog: false)
        }
        burstArrivals[ruleID] = arrivals
    }

    private func process(path: String, rule: FolderRule, isBacklog: Bool) {
        guard !inFlight.contains(path) else { return }
        inFlight.insert(path)
        let folder = URL(fileURLWithPath: rule.folderPath)
        Task { [weak self] in
            guard let self else { return }
            defer { Task { @MainActor in self.inFlight.remove(path) } }
            guard let facts = await self.waitForSettledFacts(path: path, folder: folder) else { return }
            switch RuleMatcher.decide(facts: facts, rule: rule) {
            case .skip:
                return
            case .run(let automationID):
                guard let automation = rule.automations.first(where: { $0.id == automationID }) else { return }
                let record = await self.pipeline.process(file: URL(fileURLWithPath: path), facts: facts, folder: rule, automation: automation)
                await self.ledger.append(record)
                await MainActor.run { self.prepend(record) }
            }
        }
    }

    /// Polls the file until its size and date are stable, then builds its facts. Gives up after about a minute.
    private func waitForSettledFacts(path: String, folder: URL) async -> FileFacts? {
        var gate = SettleGate(quietPeriod: 1.0)
        for _ in 0..<120 {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            let modified = attributes[.modificationDate] as? Date ?? .distantPast
            if gate.observe(size: size, modified: modified, now: Date()) {
                return FileFactsReader.facts(for: URL(fileURLWithPath: path), folder: folder)
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return nil
    }

    private func prepend(_ record: SavingsRecord) {
        recent.insert(record, at: 0)
        if recent.count > 500 { recent.removeLast(recent.count - 500) }
    }

    private func loadRecent() async {
        let all = await ledger.all()
        recent = Array(all.suffix(500).reversed())
    }

    /// Clears the ledger after the user confirms. Files already optimised are not changed back.
    public func clearHistory() {
        recent = []
        Task { await ledger.clear() }
    }
}
