import Foundation

/// Checks the focused field after a pause in typing, underlines what it finds and
/// offers suggestions when the caret enters a flagged word. Text and issues are
/// held only while their underlines are current, and never saved or logged.
@MainActor
public final class LiveChecker {
    /// The wait before checking after a change of place, or after a card action.
    private static let settleDelay = Duration.milliseconds(300)
    /// A selection change this soon after an edit is the edit moving the caret.
    private static let caretEcho = Duration.milliseconds(150)

    /// The last finished check.
    private struct Current {
        var snapshot: FieldSnapshot
        /// The checked text; issues are shifted from it into field coordinates.
        var text: String
        var checked: TextSpan
        var issues: [WritingIssue]
        var rects: [TextSpan: CGRect]
    }

    private let settings: WritingSettingsStore
    private let checker: any WritingChecking
    private let fields: any FieldAccessing
    private let observer: any FieldObserving
    private let underlines: any UnderlinePresenting
    private let card: any SuggestionCardPresenting
    private let inserter: any TextInserting
    private let now: () -> ContinuousClock.Instant
    private let sleep: @Sendable (Duration) async throws -> Void

    private var current: Current?
    private var lastEdit: ContinuousClock.Instant?
    private var generation = 0
    private var selectionGeneration = 0
    /// The one request the spell checker is working on. Cancelling does not end
    /// it early, so a newer check waits for it.
    private var request: Task<[WritingIssue], Never>?

    public private(set) var isRunning = false
    /// The scheduled check.
    var pending: Task<Void, Never>?
    /// The caret lookup after a selection change.
    private(set) var selectionTask: Task<Void, Never>?
    /// The fix being applied from the card.
    private(set) var applyTask: Task<Void, Never>?

    public init(settings: WritingSettingsStore, checker: any WritingChecking, fields: any FieldAccessing,
                observer: any FieldObserving, underlines: any UnderlinePresenting,
                card: any SuggestionCardPresenting, inserter: any TextInserting,
                now: @escaping () -> ContinuousClock.Instant = { .now },
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.settings = settings
        self.checker = checker
        self.fields = fields
        self.observer = observer
        self.underlines = underlines
        self.card = card
        self.inserter = inserter
        self.now = now
        self.sleep = sleep
    }

    /// No-op unless underlines are on and Accessibility is allowed.
    public func start() {
        guard !isRunning, settings.value.underlineAsYouType, fields.isTrusted else { return }
        isRunning = true
        checker.setIgnoredWords(settings.ignoredWords)
        observer.start { [weak self] event in self?.handle(event) }
        // The observer says nothing about the app already in front.
        schedule(after: Self.settleDelay)
    }

    /// Stops observing, hides everything and drops all text.
    public func stop() {
        isRunning = false
        observer.stop()
        dismiss()
    }

    /// Hides everything and drops the current text and any work on it, until the next event.
    func dismiss() {
        generation += 1
        pending?.cancel()
        pending = nil
        lastEdit = nil
        drop()
    }

    /// Follows a change to the settings.
    func settingsChanged() {
        guard settings.value.underlineAsYouType else {
            if isRunning { stop() }
            return
        }
        if isRunning { recheck() } else { start() }
    }

    /// Hides and checks again soon.
    func recheck() {
        guard isRunning else { return }
        drop()
        schedule(after: Self.settleDelay)
    }

    func handle(_ event: FieldEvent) {
        guard isRunning else { return }
        switch event {
        case .valueChanged:
            drop()
            lastEdit = now()
            schedule(after: debounce)
        case .focusChanged, .appChanged:
            dismiss()
            guard fields.isTrusted else { return }
            schedule(after: Self.settleDelay)
        case .windowChanged, .scrolled:
            drop()
            schedule(after: debounce)
        case .selectionChanged:
            selectionChanged()
        }
    }

    private var debounce: Duration { .milliseconds(max(0, settings.value.debounceMilliseconds)) }

    /// Forgets the last check and takes its underlines and card off the screen.
    private func drop() {
        selectionGeneration += 1
        selectionTask?.cancel()
        current = nil
        underlines.hide()
        card.hide()
    }

    // MARK: Checking

    private func schedule(after delay: Duration) {
        generation += 1
        let job = generation
        pending?.cancel()
        pending = Task { [weak self, sleep] in
            do { try await sleep(delay) } catch { return }
            await self?.check(job)
        }
    }

    private func isCurrent(_ job: Int) -> Bool {
        job == generation && !Task.isCancelled
    }

    private func check(_ job: Int) async {
        guard isCurrent(job) else { return }
        let typing = lastEdit.map { now() - $0 < debounce + Self.settleDelay } ?? false

        let focused = await fields.focusedField()
        guard isCurrent(job) else { return }
        guard let snapshot = focused, !snapshot.isSecure, snapshot.kind == .text,
              WritingAppRules.underlinesAllowed(bundleID: snapshot.bundleID, settings: settings.value),
              let span = CheckWindow.span(length: snapshot.length, visible: snapshot.visible,
                                          caret: snapshot.selection)
        else { return drop() }

        let read = await fields.text(in: snapshot, span: span)
        guard isCurrent(job) else { return }
        guard let text = read else { return drop() }

        while let running = request {
            _ = await running.value
            guard isCurrent(job) else { return }
        }
        let running = Task { [weak self, checker] in
            let found = await checker.check(text, complete: false)
            self?.request = nil
            return found
        }
        request = running
        let raw = await running.value
        guard isCurrent(job) else { return }

        let issues = IssueFilter.visible(raw, checked: span, fieldLength: snapshot.length,
                                         caret: snapshot.selection, typing: typing, settings: settings.value)
        let rects = issues.isEmpty ? [:] : await fields.bounds(in: snapshot, spans: issues.map(\.span))
        guard isCurrent(job) else { return }

        current = Current(snapshot: snapshot, text: text, checked: span, issues: issues, rects: rects)
        card.hide()
        underlines.show(issues.compactMap { issue in
            rects[issue.span].map { UnderlineMark(id: issue.id, kind: issue.kind, rect: $0) }
        })
    }

    // MARK: The card

    private func selectionChanged() {
        if let lastEdit, now() - lastEdit < Self.caretEcho { return }
        selectionGeneration += 1
        selectionTask?.cancel()
        guard current != nil else { return card.hide() }
        let job = selectionGeneration
        selectionTask = Task { [weak self, fields] in
            let focused = await fields.focusedField()
            self?.showCard(for: focused, job: job)
        }
    }

    private func showCard(for focused: FieldSnapshot?, job: Int) {
        guard job == selectionGeneration, !Task.isCancelled, let current else { return }
        // Nil also covers blocked apps and apps that stopped answering.
        guard let focused, !focused.isSecure else { return drop() }
        // Keys and scrollbars can scroll without a scroll event, leaving the
        // underlines where the words used to be.
        guard focused.field == current.snapshot.field, focused.visible == current.snapshot.visible
        else { return recheck() }
        guard let issue = IssueFilter.issue(at: focused.selection, in: current.issues),
              let rect = current.rects[issue.span]
        else { return card.hide() }

        let snapshot = current.snapshot
        // The checker knows the issue by its place in the string it was given.
        var original = issue
        original.span = issue.span.shifted(by: -current.checked.location)
        original.sentence = issue.sentence?.shifted(by: -current.checked.location)
        let text = current.text
        card.show(
            SuggestionCardContent(issue: issue, appName: snapshot.appName),
            anchor: rect,
            actions: SuggestionCardActions(
                apply: { [weak self] suggestion in self?.apply(suggestion, to: issue, in: snapshot) },
                ignore: { [weak self] in self?.ignore(original, in: text) },
                learn: { [weak self] in self?.learn(issue.flagged) },
                neverInApp: { [weak self] in self?.exclude(snapshot.bundleID) }
            )
        )
    }

    private func apply(_ suggestion: String, to issue: WritingIssue, in snapshot: FieldSnapshot) {
        guard isRunning else { return }
        dismiss()
        applyTask = Task { [weak self, fields, inserter] in
            let outcome = await fields.replace(issue.span, expecting: issue.flagged, with: suggestion, in: snapshot)
            guard let self, isRunning else { return }
            if outcome == .selectedOnly {
                _ = await inserter.insert(suggestion, expecting: nil, replacing: issue.flagged, method: .paste,
                                          smartSpacing: false, restoreClipboard: true)
            }
            recheck()
        }
    }

    private func ignore(_ issue: WritingIssue, in text: String) {
        guard isRunning else { return }
        checker.ignore(issue, in: text)
        if issue.kind == .spelling { settings.addIgnoredWord(issue.flagged) }
        recheck()
    }

    private func learn(_ word: String) {
        guard isRunning else { return }
        checker.learn(word)
        recheck()
    }

    private func exclude(_ bundleID: String?) {
        guard isRunning else { return }
        if let bundleID { settings.exclude(bundleID: bundleID) }
        dismiss()
    }
}
