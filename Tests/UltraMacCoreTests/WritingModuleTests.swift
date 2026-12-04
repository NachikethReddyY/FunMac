import AppKit
import Carbon
import SwiftUI
import Testing
@testable import UltraMacCore

@MainActor
struct WritingModuleTests {
    @MainActor
    private final class Shown {
        var models: [WritingPanelModel] = []
        var trustRequests = 0
    }

    private let checker = FakeWritingChecker()
    private let rewriter = FakeWritingRewriter()
    private let fields = FakeFieldAccess()
    private let observer = FakeFieldObserver()
    private let underlines = FakeUnderlines()
    private let card = FakeCard()
    private let inserter = FakeWritingInserter()
    private let shown = Shown()
    private let center = NotificationCenter()

    private func makeModule(front: String = "com.apple.TextEdit") -> WritingModule {
        let module = WritingModule(
            defaults: UserDefaults(suiteName: UUID().uuidString)!, inserter: inserter, checker: checker,
            rewriter: rewriter, fields: fields, observer: observer, underlines: underlines, card: card
        )
        let shown = shown
        module.presentPanel = { shown.models.append($0) }
        module.frontApp = { (front, "Front") }
        module.requestTrust = { shown.trustRequests += 1 }
        module.activationCenter = center
        return module
    }

    private func open(_ module: WritingModule, _ mode: WritingPanelModel.Mode = .check) async -> WritingPanelModel? {
        module.start(context: TestActionContext())
        module.openPanel(mode)
        await module.openTask?.value
        return shown.models.last
    }

    @Test func identity() {
        let module = makeModule()
        #expect(module.id == "writing")
        #expect(module.name == "Spelling & Grammar")
        #expect(module.symbol == "textformat.abc.dottedunderline")
        #expect(module.summary == WritingModule.summaryText)
        #expect(module.category == .keyboard)
        #expect(!module.enabledByDefault)
        #expect((module as any FunModule).settingsView != nil)
    }

    @Test func actionsAndShortcuts() {
        let actions = makeModule().actions
        #expect(actions.map(\.id) == ["writing.check", "writing.rewrite", "writing.underlines"])
        #expect(actions.map(\.defaultShortcut) == [
            KeyCombo(keyCode: 5, modifiers: UInt32(controlKey | optionKey)),
            KeyCombo(keyCode: 15, modifiers: UInt32(controlKey | optionKey)),
            nil,
        ])
    }

    @Test func shortcutsDoNotClashWithTheCatalog() {
        let others = ModuleCatalog.all
            .map { $0.factory(ModuleEnvironment()) }
            .filter { $0.id != WritingModule.moduleID }
            .flatMap { $0.actions.compactMap(\.defaultShortcut) }
        #expect(!others.contains(WritingModule.checkShortcut))
        #expect(!others.contains(WritingModule.rewriteShortcut))
    }

    @Test func initTouchesNothing() {
        _ = makeModule()
        #expect(observer.starts == 0)
        #expect(checker.ignoredWords.isEmpty)
        #expect(checker.checked.isEmpty)
        #expect(underlines.hides == 0)
        #expect(inserter.selectionReads == 0)
    }

    @Test func startAndStopAreIdempotent() {
        let module = makeModule()
        module.start(context: TestActionContext())
        module.start(context: TestActionContext())
        #expect(observer.starts == 1)
        module.stop()
        module.stop()
        #expect(observer.stops == 1)
        #expect(module.liveChecker == nil)
    }

    @Test func theToggleFollowsAndFlipsTheSetting() {
        let module = makeModule()
        let context = TestActionContext()
        module.start(context: context)
        #expect(module.actions.last?.title == "Pause Underlines")
        module.actions.last?.run(context)
        #expect(module.actions.last?.title == "Resume Underlines")
        #expect(module.liveChecker?.isRunning == false)
        module.actions.last?.run(context)
        #expect(module.actions.last?.title == "Pause Underlines")
        #expect(module.liveChecker?.isRunning == true)
        #expect(observer.starts == 2)
        module.stop()
    }

    @Test func underlinesStartOnAnAppSwitchOnceAccessibilityIsAllowed() {
        fields.isTrusted = false
        let module = makeModule()
        module.start(context: TestActionContext())
        #expect(observer.starts == 0)
        fields.isTrusted = true
        center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        #expect(observer.starts == 1)
        module.stop()
        center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        #expect(observer.starts == 1)
    }

    @Test func nothingOpensWhileStopped() async {
        let module = makeModule()
        module.openPanel(.check)
        await module.openTask?.value
        #expect(shown.models.isEmpty)
        #expect(inserter.selectionReads == 0)
    }

    @Test func noFocusIsAProblem() async {
        inserter.snapshot = nil
        let model = await open(makeModule())
        #expect(model?.checkState == .problem("Click into some text in another app, then try again."))
    }

    @Test func aPasswordFieldIsNotRead() async {
        inserter.snapshot?.isSecure = true
        inserter.selected = "secret"
        let model = await open(makeModule())
        #expect(model?.checkState == .problem("A password field is focused."))
        #expect(model?.original == "")
        #expect(inserter.selectionReads == 0)
    }

    @Test func aBlockedAppIsNotRead() async {
        inserter.snapshot = FocusSnapshot(pid: 42, bundleID: "com.1password.1password", appName: "1Password")
        let model = await open(makeModule())
        #expect(model?.checkState == .problem("Ultra Mac doesn't read text in 1Password."))
        #expect(inserter.selectionReads == 0)
    }

    @Test func aBlockedFrontAppIsRefusedBeforeAnySnapshot() async {
        let model = await open(makeModule(front: "com.bitwarden.desktop"))
        #expect(model?.checkState == .problem("Ultra Mac doesn't read text in Front."))
        #expect(inserter.selectionReads == 0)
    }

    @Test(arguments: [nil, ""] as [String?])
    func noSelectionIsAProblem(selected: String?) async {
        inserter.selected = selected
        let model = await open(makeModule(), .rewrite)
        #expect(model?.checkState == .problem("Select the text to check first."))
        #expect(await rewriter.prewarms == 0)
    }

    @Test func aHugeSelectionIsAProblem() async {
        inserter.selected = String(repeating: "a", count: WritingLimits.selectionCharacters + 1)
        let model = await open(makeModule())
        #expect(model?.checkState == .problem("Select less text: up to 20,000 characters."))
    }

    @Test func aSelectionOpensTheModelAndPrewarmsForRewrite() async {
        inserter.selected = "Ths"
        let model = await open(makeModule(), .rewrite)
        #expect(model?.original == "Ths")
        #expect(model?.mode == .rewrite)
        #expect(model?.target == .init(appName: "TextEdit", canReplace: true))
        for _ in 0..<100 where await rewriter.prewarms == 0 { await Task.yield() }
        #expect(await rewriter.prewarms == 1)
    }

    @Test func terminalsOnlyCopy() async {
        inserter.snapshot = FocusSnapshot(pid: 42, bundleID: "com.apple.Terminal", appName: "Terminal")
        inserter.selected = "ls\n"
        let model = await open(makeModule())
        #expect(model?.target.canReplace == false)
        model?.commit()
        #expect(inserter.copied == ["ls\n"])
        #expect(inserter.expected.isEmpty)
    }

    /// The panel's model with its one mistake in `selected` fixed.
    private func openAndFix(_ module: WritingModule, selected: String) async -> WritingPanelModel? {
        inserter.selected = selected
        let issue = WritingIssue(kind: .spelling, span: TextSpan(NSString(string: selected).range(of: "Ths")),
                                 flagged: "Ths", suggestions: ["This"])
        checker.results[selected] = [issue]
        let model = await open(module)
        model?.start()
        await model?.checkTask?.value
        model?.apply("This", to: issue.id)
        return model
    }

    @Test func aSecondPressWhileReadingTheSelectionIsIgnored() async {
        inserter.selected = "Ths"
        inserter.holdsSelection = true
        let module = makeModule()
        module.start(context: TestActionContext())
        module.openPanel(.check)
        while inserter.selectionReads == 0 { await Task.yield() }
        module.openPanel(.rewrite)
        for _ in 0..<20 { await Task.yield() }
        #expect(inserter.selectionReads == 1)
        inserter.releaseSelection()
        await module.openTask?.value
        #expect(shown.models.map(\.mode) == [.check])
        module.openPanel(.rewrite)
        await module.openTask?.value
        #expect(shown.models.map(\.mode) == [.check, .rewrite])
    }

    @Test func withoutAccessibilityThePanelOffersToAllowIt() async {
        fields.isTrusted = false
        let module = makeModule()
        let model = await open(module)
        #expect(model?.checkState == .problem(WritingModule.accessibilityMessage))
        #expect(inserter.selectionReads == 0)
        #expect(shown.trustRequests == 0)
        model?.allow?()
        #expect(shown.trustRequests == 1)
        module.stop()
    }

    @Test func otherProblemsOfferNoAllowButton() async {
        let model = await open(makeModule())
        #expect(model?.problem != nil)
        #expect(model?.allow == nil)
    }

    @Test func replaceInsertsOverTheOriginalSelection() async {
        let module = makeModule()
        let model = await openAndFix(module, selected: " Ths \n")
        model?.commit()
        await module.replaceTask?.value
        #expect(inserter.inserted == [" This \n"])
        #expect(inserter.replacing == [" Ths \n"])
        #expect(inserter.expected == [inserter.snapshot])
        #expect(inserter.copied.isEmpty)
    }

    @Test func aRefusedReplaceCopiesInsteadAndSaysWhy() async {
        inserter.outcome = .refused("The selection changed while editing.")
        let module = makeModule()
        let model = await openAndFix(module, selected: "Ths")
        model?.commit()
        await module.replaceTask?.value
        #expect(inserter.copied == ["This"])
        #expect(shown.models.count == 2)
        #expect(shown.models.last?.problem == "Copied instead of replaced. The selection changed. Press ⌘V to paste.")
        #expect(shown.models.last?.allow == nil)
        #expect(shown.trustRequests == 0)
    }

    @Test func aReplaceRefusedForLackOfAccessibilityOffersToAllowIt() async {
        inserter.outcome = .refused("Allow Accessibility so Ultra Mac can type for you.")
        let module = makeModule()
        let model = await openAndFix(module, selected: "Ths")
        fields.isTrusted = false
        model?.commit()
        await module.replaceTask?.value
        #expect(inserter.copied == ["This"])
        #expect(shown.trustRequests == 0)
        shown.models.last?.allow?()
        #expect(shown.trustRequests == 1)
    }

    @Test(arguments: [
        (" Ths is.\n", "This is.", " This is.\n"),
        ("\n\tteh\n\n", "\n\tthe\n\n", "\n\tthe\n\n"),
        ("teh", "the", "the"),
        ("  ", "x", "x"),
    ])
    func surroundingSpaceSurvivesATrimmedRewrite(original: String, new: String, expected: String) {
        #expect(WritingModule.keepingSurroundingSpace(of: original, in: new) == expected)
    }
}

@MainActor
private final class TestActionContext: ActionContext {
    let hotkeys: HotkeyServing = TestHotkeys()
    let overlays: OverlayServing = TestOverlays()
    let shortcuts = ShortcutQuery()
}

@MainActor
private final class TestHotkeys: HotkeyServing {
    func register(_ combo: KeyCombo, owner: String, handler: @escaping () -> Void) throws -> HotkeyToken {
        HotkeyToken(combo: combo)
    }
    func unregister(_ token: HotkeyToken) {}
}

@MainActor
private final class TestOverlays: OverlayServing {
    func show<V: View>(id: String, level: OverlayLevel, @ViewBuilder content: @escaping (ScreenInfo) -> V) {}
    func hide(id: String) {}
}
