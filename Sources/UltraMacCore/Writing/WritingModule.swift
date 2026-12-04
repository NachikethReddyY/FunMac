import AppKit
import Carbon
import SwiftUI

/// The Spelling & Grammar feature: underlines while typing, and a panel that
/// checks or rewrites the selected text.
@MainActor
public final class WritingModule: FunModule {
    public static let moduleID = "writing"
    public static let checkActionID = "writing.check"
    public static let rewriteActionID = "writing.rewrite"
    public static let toggleActionID = "writing.underlines"
    public static let checkShortcut = KeyCombo(keyCode: UInt32(kVK_ANSI_G), modifiers: UInt32(controlKey | optionKey))
    public static let rewriteShortcut = KeyCombo(keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(controlKey | optionKey))
    public static let summaryText = "Underlines spelling and grammar mistakes as you type and fixes them in one click. Check or rewrite selected text in any app with Apple Intelligence. Nothing leaves this Mac."

    public let id = WritingModule.moduleID
    public let name = "Spelling & Grammar"
    public let symbol = "textformat.abc.dottedunderline"
    public let summary = WritingModule.summaryText
    public let category: ModuleCategory = .keyboard
    public let enabledByDefault = false

    /// What exists only while the feature is on.
    private struct Running {
        var inserter: any TextInserting
        var checker: any WritingChecking
        var fields: any FieldAccessing
        var live: LiveChecker
    }

    let settings: WritingSettingsStore
    private let injectedInserter: (any TextInserting)?
    private let injectedChecker: (any WritingChecking)?
    private let rewriter: (any WritingRewriting)?
    private let injectedFields: (any FieldAccessing)?
    private let injectedObserver: (any FieldObserving)?
    private let injectedUnderlines: (any UnderlinePresenting)?
    private let injectedCard: (any SuggestionCardPresenting)?
    private let panel = WritingPanelController()
    private var running: Running?
    private var activationToken: NSObjectProtocol?

    /// Replaceable, so tests need no window, front app or permission prompt.
    var presentPanel: (@MainActor (WritingPanelModel) -> Void)?
    var frontApp: @MainActor () -> (bundleID: String?, name: String?) = {
        let app = NSWorkspace.shared.frontmostApplication
        return (app?.bundleIdentifier, app?.localizedName)
    }
    var requestTrust: @MainActor () -> Void = { ClipboardPaster.systemRequestTrust() }
    var activationCenter = NSWorkspace.shared.notificationCenter

    var liveChecker: LiveChecker? { running?.live }
    private(set) var openTask: Task<Void, Never>?
    private(set) var replaceTask: Task<Void, Never>?
    /// From a hotkey until its panel is shown.
    private var isOpening = false

    public init(defaults: UserDefaults = .standard,
                inserter: (any TextInserting)? = nil,
                checker: (any WritingChecking)? = nil,
                rewriter: (any WritingRewriting)? = WritingRewriters.makeDefault(),
                fields: (any FieldAccessing)? = nil,
                observer: (any FieldObserving)? = nil,
                underlines: (any UnderlinePresenting)? = nil,
                card: (any SuggestionCardPresenting)? = nil) {
        settings = WritingSettingsStore(defaults: defaults)
        injectedInserter = inserter
        injectedChecker = checker
        self.rewriter = rewriter
        injectedFields = fields
        injectedObserver = observer
        injectedUnderlines = underlines
        injectedCard = card
    }

    public var actions: [FunAction] {
        let underlining = settings.value.underlineAsYouType
        return [
            FunAction(id: Self.checkActionID, title: "Check Spelling & Grammar", symbol: "text.badge.checkmark",
                      defaultShortcut: Self.checkShortcut) { [weak self] _ in self?.openPanel(.check) },
            FunAction(id: Self.rewriteActionID, title: "Rewrite Selection", symbol: "sparkles",
                      defaultShortcut: Self.rewriteShortcut) { [weak self] _ in self?.openPanel(.rewrite) },
            FunAction(id: Self.toggleActionID, title: underlining ? "Pause Underlines" : "Resume Underlines",
                      symbol: underlining ? "pause.circle" : "play.circle") { [weak self] _ in
                self?.settings.update { $0.underlineAsYouType.toggle() }
            },
        ]
    }

    public var settingsView: AnyView? {
        AnyView(WritingSettingsView(
            store: settings,
            ignoredWordsCleared: { [weak self] in self?.ignoredWordsCleared() },
            accessibilityAllowed: { [weak self] in self?.liveChecker?.start() }
        ))
    }

    public func start(context: ActionContext) {
        guard running == nil else { return }
        let inserter = injectedInserter ?? SystemTextInserter()
        let checker = injectedChecker ?? SpellingGrammarChecker()
        let fields = injectedFields ?? AXFieldAccess()
        let live = LiveChecker(
            settings: settings, checker: checker, fields: fields,
            observer: injectedObserver ?? FocusObserver(),
            underlines: injectedUnderlines ?? UnderlineOverlay(),
            card: injectedCard ?? SuggestionCardController(),
            inserter: inserter
        )
        running = Running(inserter: inserter, checker: checker, fields: fields, live: live)
        settings.reload()
        // The panel uses these even when underlines never start.
        checker.setIgnoredWords(settings.ignoredWords)
        settings.onChange = { [weak live] _ in live?.settingsChanged() }
        // Accessibility may be allowed after this. Switching apps is how the person
        // comes back from System Settings, so try again then, with no polling.
        activationToken = activationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak live] _ in
            MainActor.assumeIsolated { live?.start() }
        }
        live.start()
    }

    public func stop() {
        guard let running else { return }
        if let activationToken { activationCenter.removeObserver(activationToken) }
        activationToken = nil
        openTask?.cancel()
        openTask = nil
        settings.onChange = nil
        running.live.stop()
        panel.close()
        // Releases the checker, which closes its spell document.
        self.running = nil
    }

    private func ignoredWordsCleared() {
        running?.checker.setIgnoredWords(settings.ignoredWords)
        running?.live.recheck()
    }

    // MARK: The panel

    func openPanel(_ mode: WritingPanelModel.Mode) {
        // A second press must not start another selection read: two would fight
        // over the clipboard.
        guard running != nil, !isOpening else { return }
        isOpening = true
        openTask = Task { [weak self] in
            await self?.prepareAndShow(mode)
            self?.isOpening = false
        }
    }

    private enum Selection {
        case text(String, FocusSnapshot)
        case problem(String, appName: String?)
        case needsAccessibility(appName: String?)
    }

    static let accessibilityMessage = "Allow Accessibility so Ultra Mac can read the selected text."

    private func prepareAndShow(_ mode: WritingPanelModel.Mode) async {
        guard !Task.isCancelled, let running else { return }
        running.live.dismiss()
        if panel.isVisible {
            panel.close()
            // Give the keyboard back to the app before asking it for its selection.
            try? await Task.sleep(for: .milliseconds(150))
        }
        let selection = await readSelection(with: running.inserter, fields: running.fields)
        guard !Task.isCancelled, self.running != nil else { return }

        let original: String
        let problem: String?
        let target: WritingPanelModel.Target
        var snapshot: FocusSnapshot?
        var allow: (@MainActor () -> Void)?
        switch selection {
        case .text(let text, let focus):
            original = text
            problem = nil
            snapshot = focus
            let canReplace = WritingAppRules.access(bundleID: focus.bundleID) == .full && focus.isEditable != false
            target = .init(appName: focus.appName, canReplace: canReplace)
        case .problem(let message, let appName):
            original = ""
            problem = message
            target = .init(appName: appName, canReplace: false)
        case .needsAccessibility(let appName):
            original = ""
            problem = Self.accessibilityMessage
            target = .init(appName: appName, canReplace: false)
            allow = allowAccessibility
        }

        let model = WritingPanelModel(
            original: original, problem: problem, target: target,
            checker: running.checker, rewriter: rewriter,
            mode: mode, tone: settings.value.defaultTone,
            replace: { [weak self] new in
                guard let snapshot else { return }
                self?.replace(original, with: Self.keepingSurroundingSpace(of: original, in: new), in: snapshot)
            },
            copy: { [inserter = running.inserter] new in
                inserter.copy(Self.keepingSurroundingSpace(of: original, in: new))
            },
            close: { [weak self] in self?.panel.close() },
            allow: allow
        )
        present(model)
        if mode == .rewrite, problem == nil, let rewriter {
            Task { await rewriter.prewarm() }
        }
    }

    private func present(_ model: WritingPanelModel) {
        if let presentPanel { presentPanel(model) } else { panel.show(model) }
    }

    private var allowAccessibility: @MainActor () -> Void {
        { [weak self] in
            self?.panel.close()
            self?.requestTrust()
        }
    }

    private func readSelection(with inserter: any TextInserting, fields: any FieldAccessing) async -> Selection {
        // Asked first: taking a focus snapshot already reads the selected text.
        let front = frontApp()
        if WritingAppRules.access(bundleID: front.bundleID) == .blocked {
            return Self.blocked(front.name)
        }
        guard fields.isTrusted else { return .needsAccessibility(appName: front.name) }
        guard let snapshot = inserter.focus() else {
            return .problem("Click into some text in another app, then try again.", appName: nil)
        }
        if WritingAppRules.access(bundleID: snapshot.bundleID) == .blocked {
            return Self.blocked(snapshot.appName)
        }
        if snapshot.isSecure {
            return .problem("A password field is focused.", appName: snapshot.appName)
        }
        guard let text = await inserter.selection(), !text.isEmpty else {
            return .problem("Select the text to check first.", appName: snapshot.appName)
        }
        guard text.utf16.count <= WritingLimits.selectionCharacters else {
            return .problem("Select less text: up to 20,000 characters.", appName: snapshot.appName)
        }
        return .text(text, snapshot)
    }

    private static func blocked(_ appName: String?) -> Selection {
        .problem("Ultra Mac doesn't read text in \(appName ?? "this app").", appName: appName)
    }

    private func replace(_ original: String, with new: String, in snapshot: FocusSnapshot) {
        guard let running else { return }
        panel.close()
        NSApp?.deactivate()
        let inserter = running.inserter
        let fields = running.fields
        replaceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            let outcome = await inserter.insert(new, expecting: snapshot, replacing: original, method: .paste,
                                                smartSpacing: false, restoreClipboard: true)
            if case .refused(let reason) = outcome {
                inserter.copy(new)
                self?.showCopiedInstead(reason, appName: snapshot.appName, trusted: fields.isTrusted)
            }
        }
    }

    /// Says why Replace did not happen, and that the text is on the clipboard.
    private func showCopiedInstead(_ reason: String, appName: String?, trusted: Bool) {
        // Not while another panel is being opened: it would take the keyboard
        // from the app whose selection is about to be read.
        guard let running, !isOpening else { return }
        present(WritingPanelModel(
            original: "", problem: Self.copiedInsteadMessage(reason),
            target: .init(appName: appName, canReplace: false),
            checker: running.checker, rewriter: nil, tone: settings.value.defaultTone,
            replace: { _ in }, copy: { _ in },
            close: { [weak self] in self?.panel.close() },
            allow: trusted ? nil : allowAccessibility
        ))
    }

    static func copiedInsteadMessage(_ reason: String) -> String {
        // The inserter words some reasons for dictation.
        let why = reason
            .replacingOccurrences(of: " while dictating", with: "")
            .replacingOccurrences(of: " while editing", with: "")
        return "Copied instead of replaced. \(why) Press ⌘V to paste."
    }

    /// Rewrites come back trimmed, but a selection may start or end with spaces or
    /// line breaks that must survive being replaced.
    static func keepingSurroundingSpace(of original: String, in new: String) -> String {
        let leading = original.prefix(while: \.isWhitespace)
        // A selection of only whitespace is all "leading".
        guard leading.endIndex < original.endIndex else { return new }
        let trailing = String(original.reversed().prefix(while: \.isWhitespace).reversed())
        var result = new
        if result.first?.isWhitespace != true { result = leading + result }
        if result.last?.isWhitespace != true { result += trailing }
        return result
    }
}
