import Foundation
import Observation

/// The state of the Spelling & Grammar panel: the draft being corrected, its
/// issues and the on-device rewrite of it. Nothing here is saved or logged.
@MainActor @Observable
final class WritingPanelModel {
    enum Mode: Equatable { case check, rewrite }
    enum CheckState: Equatable { case checking, done, problem(String) }
    enum RewriteState: Equatable {
        case idle, working(RewriteTone), result(RewriteTone, String), failed(String), unavailable(String)
    }
    struct Target: Equatable { var appName: String?; var canReplace: Bool }

    static let timeoutMessage = "Apple Intelligence took too long. Try again."
    static let failureMessage = "Apple Intelligence couldn't rewrite this. Try a shorter or different selection."

    let original: String
    let target: Target
    private(set) var draft: String
    /// Spans are relative to `draft`.
    private(set) var issues: [WritingIssue] = []
    var selectedIssueID: String?
    var mode: Mode {
        didSet { if mode != oldValue { modeChanged() } }
    }
    var tone: RewriteTone
    private(set) var checkState: CheckState
    private(set) var rewriteState: RewriteState = .idle

    var hasChanges: Bool { draft != original }

    /// "Replace in Mail", "Replace", or "Copy" when the text cannot be replaced.
    var commitTitle: String {
        guard target.canReplace else { return "Copy" }
        return target.appName.map { "Replace in \($0)" } ?? "Replace"
    }

    /// Set when there is no text to work on; the panel shows only this message.
    var problem: String? {
        if case .problem(let message) = checkState { message } else { nil }
    }

    var selectedIssue: WritingIssue? { issues.first { $0.id == selectedIssueID } }
    var canFixAll: Bool { issues.contains { !$0.suggestions.isEmpty } }
    var isRewriteAvailable: Bool { rewriter != nil && modelStatus() == .available }

    /// Internal, so tests can await the work.
    @ObservationIgnored private(set) var checkTask: Task<Void, Never>?
    @ObservationIgnored private(set) var rewriteTask: Task<Void, Never>?
    @ObservationIgnored private var timeoutTask: Task<Void, Never>?
    @ObservationIgnored private var checkGeneration = 0
    @ObservationIgnored private var rewriteGeneration = 0
    @ObservationIgnored private var started = false
    @ObservationIgnored private let checker: any WritingChecking
    @ObservationIgnored private let rewriter: (any WritingRewriting)?
    @ObservationIgnored private let modelStatus: () -> LocalModelStatus
    @ObservationIgnored private let timeout: Duration
    @ObservationIgnored private let replace: @MainActor (String) -> Void
    @ObservationIgnored private let copy: @MainActor (String) -> Void
    @ObservationIgnored private let close: @MainActor () -> Void
    /// Set when the problem is that Accessibility is not allowed; asks for it.
    @ObservationIgnored let allow: (@MainActor () -> Void)?

    init(original: String, problem: String? = nil, target: Target,
         checker: any WritingChecking, rewriter: (any WritingRewriting)?,
         modelStatus: @escaping () -> LocalModelStatus = { .current },
         mode: Mode = .check, tone: RewriteTone,
         timeout: Duration = WritingRewriters.timeout,
         replace: @escaping @MainActor (String) -> Void,
         copy: @escaping @MainActor (String) -> Void,
         close: @escaping @MainActor () -> Void,
         allow: (@MainActor () -> Void)? = nil) {
        self.original = original
        self.draft = original
        self.target = target
        self.checker = checker
        self.rewriter = rewriter
        self.modelStatus = modelStatus
        self.mode = mode
        self.tone = tone
        self.timeout = timeout
        self.replace = replace
        self.copy = copy
        self.close = close
        self.allow = allow
        checkState = problem.map(CheckState.problem) ?? .checking
    }

    /// Checks the text, and rewrites it when opened for that. Later calls do nothing.
    func start() {
        guard !started, problem == nil else { return }
        started = true
        runCheck()
        if mode == .rewrite { rewrite(tone) }
    }

    // MARK: Issues

    func apply(_ suggestion: String, to issueID: String) {
        guard let issue = issues.first(where: { $0.id == issueID }),
              TextEdits.substring(draft, issue.span) == issue.flagged,
              let edited = TextEdits.apply(suggestion, at: issue.span, in: draft)
        else { return }
        draft = edited
        issues = TextEdits.shift(issues, editedAt: issue.span, delta: suggestion.utf16.count - issue.span.length)
        select(from: issue.span.location)
        draftChanged()
    }

    func fixAll() {
        let result = TextEdits.applyFirstSuggestions(issues, to: draft)
        guard !result.fixed.isEmpty else { return }
        draft = result.text
        // Right to left, so each span still holds when its turn comes.
        for issue in result.fixed.reversed() {
            guard let suggestion = issue.suggestions.first else { continue }
            issues = TextEdits.shift(issues, editedAt: issue.span, delta: suggestion.utf16.count - issue.span.length)
        }
        select(from: 0)
        resetRewrite()
        runCheck()
    }

    func ignore(_ issueID: String) {
        guard let issue = issues.first(where: { $0.id == issueID }) else { return }
        checker.ignore(issue, in: draft)
        remove(issue)
    }

    /// Spelling only.
    func learn(_ issueID: String) {
        guard let issue = issues.first(where: { $0.id == issueID }), issue.kind == .spelling else { return }
        checker.learn(issue.flagged)
        remove(issue)
    }

    func selectNext() { step(1) }
    func selectPrevious() { step(-1) }

    /// 1-based, for the selected issue.
    func applySuggestion(number: Int) {
        guard let issue = selectedIssue, issue.suggestions.indices.contains(number - 1) else { return }
        apply(issue.suggestions[number - 1], to: issue.id)
    }

    // MARK: Rewriting

    func rewrite(_ tone: RewriteTone) {
        guard problem == nil else { return }
        self.tone = tone
        stopRewrite()
        guard let rewriter, modelStatus() == .available else {
            rewriteState = .unavailable(unavailableMessage)
            return
        }
        rewriteState = .working(tone)
        let generation = rewriteGeneration
        let text = draft
        rewriteTask = Task { [weak self] in
            let state: RewriteState
            do {
                state = .result(tone, try await rewriter.rewrite(text, tone: tone))
            } catch let failure as RewriteFailure {
                state = .failed(failure.message)
            } catch {
                state = .failed(Self.failureMessage)
            }
            self?.finishRewrite(state, generation: generation)
        }
        // A separate clock, not a task group: a group would wait for a model
        // call that ignores cancellation.
        timeoutTask = Task { [weak self, timeout] in
            do { try await Task.sleep(for: timeout) } catch { return }
            self?.finishRewrite(.failed(Self.timeoutMessage), generation: generation)
        }
    }

    /// Stops a rewrite that is still running.
    func cancelRewrite() {
        guard case .working = rewriteState else { return }
        resetRewrite()
    }

    /// Makes the rewrite the draft and checks it.
    func useRewrite() {
        guard case .result(_, let text) = rewriteState else { return }
        draft = text
        issues = []
        selectedIssueID = nil
        resetRewrite()
        mode = .check
        runCheck()
    }

    // MARK: Finishing

    func commit() {
        if problem == nil {
            if !target.canReplace {
                copy(currentText)
            } else if currentText != original {
                // Pasting unchanged text would only disturb the app's formatting.
                replace(currentText)
            }
        }
        close()
    }

    /// The rewrite in Rewrite mode, when there is one; otherwise the draft.
    func copyCurrent() {
        guard problem == nil else { return }
        copy(currentText)
    }

    func cancel() {
        checkGeneration += 1
        checkTask?.cancel()
        stopRewrite()
        if case .working = rewriteState { rewriteState = .idle }
    }

    func perform(_ command: WritingKeyCommand) {
        if command == .close {
            cancel()
            close()
            return
        }
        if command == .commit {
            commit()
            return
        }
        guard problem == nil else { return }
        switch command {
        case .commit, .close: break
        case .copy: copyCurrent()
        case .showCheck: mode = .check
        case .showRewrite: mode = .rewrite
        case .nextIssue: selectNext()
        case .previousIssue: selectPrevious()
        case .applySuggestion(let number): applySuggestion(number: number)
        case .fixAll: fixAll()
        case .chooseTone(let number):
            let tones = RewriteTone.allCases
            if tones.indices.contains(number - 1) { rewrite(tones[number - 1]) }
        }
    }

    // MARK: Private

    private var currentText: String {
        if mode == .rewrite, case .result(_, let text) = rewriteState { text } else { draft }
    }

    private var unavailableMessage: String {
        // With no rewriter on a Mac whose model is ready, the system is too old.
        WritingRewriters.message(for: modelStatus())
            ?? WritingRewriters.message(for: .unsupportedSystem)
            ?? Self.failureMessage
    }

    private func modeChanged() {
        guard mode == .rewrite, problem == nil else { return }
        switch rewriteState {
        case .idle, .unavailable:
            rewriteState = isRewriteAvailable ? .idle : .unavailable(unavailableMessage)
        case .working, .result, .failed:
            break
        }
    }

    private func runCheck() {
        checkTask?.cancel()
        checkGeneration += 1
        let generation = checkGeneration
        let text = draft
        checkState = .checking
        checkTask = Task { [weak self, checker] in
            guard !Task.isCancelled else { return }
            let found = await checker.check(text, complete: true)
            guard let self, generation == checkGeneration else { return }
            issues = found.sorted { $0.span.location < $1.span.location }
            if selectedIssue == nil { selectedIssueID = issues.first?.id }
            checkState = .done
        }
    }

    private func draftChanged() {
        // A rewrite of the earlier text would undo the fix if committed.
        resetRewrite()
        if checkState == .checking { runCheck() }
    }

    private func remove(_ issue: WritingIssue) {
        issues.removeAll { $0.id == issue.id }
        if selectedIssueID == issue.id { select(from: issue.span.location) }
        // A check already running may have been asked before this decision.
        if checkState == .checking { runCheck() }
    }

    /// Selects the first issue at or after `location`, wrapping to the start.
    private func select(from location: Int) {
        selectedIssueID = (issues.first { $0.span.location >= location } ?? issues.first)?.id
    }

    private func step(_ delta: Int) {
        guard !issues.isEmpty else { return }
        guard let current = issues.firstIndex(where: { $0.id == selectedIssueID }) else {
            selectedIssueID = (delta > 0 ? issues.first : issues.last)?.id
            return
        }
        selectedIssueID = issues[(current + delta + issues.count) % issues.count].id
    }

    private func stopRewrite() {
        rewriteGeneration += 1
        rewriteTask?.cancel()
        timeoutTask?.cancel()
    }

    private func resetRewrite() {
        stopRewrite()
        rewriteState = .idle
    }

    private func finishRewrite(_ state: RewriteState, generation: Int) {
        guard generation == rewriteGeneration else { return }
        stopRewrite()
        rewriteState = state
    }
}
