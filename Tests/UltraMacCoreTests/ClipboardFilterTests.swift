import AppKit
import Foundation
import Testing
@testable import UltraMacCore

private let filterTime = Date(timeIntervalSince1970: 5_000_000)

private func entry(_ payload: ClipboardPayload, pinned: Bool = false) -> ClipboardItem {
    ClipboardItem(payload: payload, sourceAppBundleID: nil, sourceAppName: nil,
                  createdAt: filterTime, lastUsedAt: filterTime, pinned: pinned)
}

struct ClipboardFilterTests {
    private let text = entry(.text("a"))
    private let rich = entry(.richText(rtf: Data(), plain: "b"))
    private let image = entry(.image(fileName: "i.png", width: 1, height: 1))
    private let file = entry(.files([URL(fileURLWithPath: "/tmp/f")]))
    private let pinned = entry(.text("p"), pinned: true)

    private var everything: [ClipboardItem] { [pinned, text, rich, image, file] }

    @Test func testEachFilterMatchesItsKinds() {
        #expect(everything.filter(ClipboardFilter.all.matches) == everything)
        #expect(everything.filter(ClipboardFilter.text.matches) == [pinned, text, rich])
        #expect(everything.filter(ClipboardFilter.images.matches) == [image])
        #expect(everything.filter(ClipboardFilter.files.matches) == [file])
        #expect(everything.filter(ClipboardFilter.pinned.matches) == [pinned])
    }

    @Test func testTitlesInOrder() {
        #expect(ClipboardFilter.allCases.map(\.title) == ["All", "Text", "Images", "Files", "Pinned"])
    }

    @Test func testCyclingWrapsBothWays() {
        #expect(ClipboardFilter.all.cycled() == .text)
        #expect(ClipboardFilter.pinned.cycled() == .all)
        #expect(ClipboardFilter.all.cycled(backwards: true) == .pinned)
    }

    @Test func testAllSplitsIntoPinnedAndRecent() {
        let sections = ClipboardFilter.sections(everything, filter: .all)
        #expect(sections.map(\.title) == ["Pinned", "Recent"])
        #expect(sections.first?.items == [pinned])
        #expect(sections.last?.items == [text, rich, image, file])
    }

    @Test func testNoPinnedItemsGivesOneUntitledSection() {
        let sections = ClipboardFilter.sections([text, image], filter: .all)
        #expect(sections.map(\.title) == [nil])
        #expect(sections.first?.items == [text, image])
    }

    @Test func testOnlyPinnedItemsLeaveOutRecent() {
        #expect(ClipboardFilter.sections([pinned], filter: .all).map(\.title) == ["Pinned"])
    }

    @Test func testOtherFiltersHaveNoHeadings() {
        let sections = ClipboardFilter.sections(everything, filter: .text)
        #expect(sections.map(\.title) == [nil])
        #expect(sections.first?.items == [pinned, text, rich])
    }

    @Test func testNothingMatchingGivesNoSections() {
        #expect(ClipboardFilter.sections([text], filter: .images).isEmpty)
        #expect(ClipboardFilter.sections([], filter: .all).isEmpty)
    }

    @Test func testQuickIndexStaysInBounds() {
        let flat = Array(repeating: text, count: 12)
        #expect(ClipboardFilter.quickIndex(forKeyEquivalent: 1, in: flat) == 0)
        #expect(ClipboardFilter.quickIndex(forKeyEquivalent: 9, in: flat) == 8)
        #expect(ClipboardFilter.quickIndex(forKeyEquivalent: 0, in: flat) == nil)
        #expect(ClipboardFilter.quickIndex(forKeyEquivalent: 10, in: flat) == nil)
        #expect(ClipboardFilter.quickIndex(forKeyEquivalent: 3, in: [text, rich]) == nil)
        #expect(ClipboardFilter.quickIndex(forKeyEquivalent: 1, in: []) == nil)
    }
}

struct ClipboardKeyCommandTests {
    private func command(
        _ keyCode: UInt16, _ characters: String? = nil, _ modifiers: NSEvent.ModifierFlags = []
    ) -> ClipboardKeyCommand? {
        ClipboardKeyCommand(keyCode: keyCode, characters: characters, modifiers: modifiers)
    }

    @Test func testArrowsReturnTabAndEscape() {
        // Real arrow events carry these extra flags.
        #expect(command(126, nil, [.numericPad, .function]) == .moveUp)
        #expect(command(125, nil, [.numericPad, .function]) == .moveDown)
        #expect(command(36) == .paste)
        #expect(command(36, nil, .shift) == .pastePlain)
        #expect(command(48) == .cycleFilter(backwards: false))
        #expect(command(48, nil, .shift) == .cycleFilter(backwards: true))
        #expect(command(53) == .escape)
    }

    @Test func testCommandShortcuts() {
        #expect(command(18, "1", .command) == .pasteRow(1))
        #expect(command(25, "9", .command) == .pasteRow(9))
        #expect(command(8, "c", .command) == .copy)
        #expect(command(35, "p", .command) == .togglePin)
        #expect(command(3, "f", .command) == .focusSearch)
        #expect(command(51, nil, .command) == .delete)
    }

    @Test func testTypingIsNotACommand() {
        #expect(command(8, "c") == nil)
        #expect(command(18, "1") == nil)
        #expect(command(51) == nil)
        #expect(command(9, "v", .command) == nil)
        #expect(command(126, nil, .shift) == nil)
    }
}

@MainActor
struct ClipboardPanelModelTests {
    private final class Recorder {
        var pasted: [(ClipboardPayload, Bool)] = []
        var copied: [ClipboardPayload] = []
        var closes = 0
        var confirm = true
    }

    private func makeStore(_ texts: [String]) throws -> ClipboardStore {
        let store = try ClipboardStore(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("panel-tests-\(UUID().uuidString)", isDirectory: true),
            policy: ClipboardPolicy(retentionLimit: 100, retentionDays: nil)
        )
        // The last text is the most recent, so it is listed first.
        for (index, text) in texts.enumerated() {
            let time = filterTime.addingTimeInterval(Double(index))
            _ = try store.add(ClipboardItem(payload: .text(text), sourceAppBundleID: nil, sourceAppName: nil,
                                            createdAt: time, lastUsedAt: time), now: filterTime)
        }
        return store
    }

    private func makeModel(_ store: ClipboardStore, _ recorder: Recorder) -> ClipboardPanelModel {
        ClipboardPanelModel(
            store: store,
            paste: { recorder.pasted.append(($0.payload, $1)) },
            copy: { recorder.copied.append($0.payload) },
            close: { recorder.closes += 1 },
            confirmClear: { recorder.confirm }
        )
    }

    private func texts(_ model: ClipboardPanelModel) -> [ClipboardPayload] {
        model.items.map(\.payload)
    }

    @Test func testKeysPasteTheHighlightedAndNumberedRows() throws {
        let recorder = Recorder()
        let model = makeModel(try makeStore(["c", "b", "a"]), recorder)
        model.perform(.moveDown)
        model.perform(.paste)
        model.perform(.pastePlain)
        model.perform(.pasteRow(3))
        model.perform(.pasteRow(4))
        model.perform(.copy)
        #expect(recorder.pasted.map(\.0) == [.text("b"), .text("b"), .text("c")])
        #expect(recorder.pasted.map(\.1) == [false, true, false])
        #expect(recorder.copied == [.text("b")])
    }

    @Test func testDeletingTheHighlightedRowHighlightsTheNext() throws {
        let model = makeModel(try makeStore(["c", "b", "a"]), Recorder())
        model.perform(.moveDown)
        model.perform(.delete)
        #expect(texts(model) == [.text("a"), .text("c")])
        #expect(model.selectedItem?.payload == .text("c"))
        model.perform(.delete)
        #expect(model.selectedItem?.payload == .text("a"))
    }

    @Test func testDeletingAnotherRowKeepsTheHighlight() throws {
        let model = makeModel(try makeStore(["c", "b", "a"]), Recorder())
        model.perform(.moveDown)
        model.delete(model.items[0])
        #expect(model.selectedItem?.payload == .text("b"))
    }

    @Test func testPinningMovesTheRowAndKeepsItHighlighted() throws {
        let model = makeModel(try makeStore(["c", "b", "a"]), Recorder())
        model.perform(.moveDown)
        model.perform(.moveDown)
        model.perform(.togglePin)
        #expect(texts(model) == [.text("c"), .text("a"), .text("b")])
        #expect(model.sections.map(\.title) == ["Pinned", "Recent"])
        #expect(model.selectedItem?.payload == .text("c"))
    }

    @Test func testSearchAndFilterResetTheHighlight() throws {
        let model = makeModel(try makeStore(["beta", "alpha two", "alpha one"]), Recorder())
        model.perform(.moveDown)
        model.query = "alpha"
        #expect(model.selection.index == 0)
        #expect(model.items.count == 2)
        model.perform(.moveDown)
        model.perform(.cycleFilter(backwards: false))
        #expect(model.filter == .text)
        #expect(model.selection.index == 0)
    }

    @Test func testEscapeClearsTheSearchBeforeClosing() throws {
        let recorder = Recorder()
        let model = makeModel(try makeStore(["a"]), recorder)
        model.query = "zzz"
        #expect(model.selectedItem == nil)
        model.perform(.escape)
        #expect(model.query.isEmpty)
        #expect(recorder.closes == 0)
        model.perform(.escape)
        #expect(recorder.closes == 1)
    }

    @Test func testClearHistoryAsksAndKeepsPinned() throws {
        let recorder = Recorder()
        let model = makeModel(try makeStore(["keep", "drop"]), recorder)
        model.togglePin(model.items[1])
        recorder.confirm = false
        model.clearHistory()
        #expect(model.items.count == 2)
        recorder.confirm = true
        model.clearHistory()
        #expect(texts(model) == [.text("keep")])
    }

    @Test func testAMissingImageCannotBePastedOrCopied() throws {
        let store = try makeStore([])
        _ = try store.add(ClipboardItem(payload: .image(fileName: "gone.png", width: 1, height: 1),
                                        sourceAppBundleID: nil, sourceAppName: nil,
                                        createdAt: filterTime, lastUsedAt: filterTime), now: filterTime)
        let recorder = Recorder()
        let model = makeModel(store, recorder)
        model.perform(.paste)
        model.perform(.copy)
        #expect(recorder.pasted.isEmpty)
        #expect(recorder.copied.isEmpty)
    }
}
