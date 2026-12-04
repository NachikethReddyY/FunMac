import Foundation
import Testing
@testable import UltraMacCore

/// A pasteboard the tests control. Changing any field bumps `changeCount`, the
/// way a real copy does.
@MainActor
private final class FakePasteboard: PasteboardReading {
    private(set) var changeCount = 0
    var types: [String] = [] { didSet { changeCount += 1 } }
    var sourceAppBundleID: String? = "com.example.editor"
    var sourceAppName: String? = "Editor"
    var strings: [String: String] = [:] { didSet { changeCount += 1 } }
    var rtfData: Data? { didSet { changeCount += 1 } }
    var files: [URL] = [] { didSet { changeCount += 1 } }
    var image: PastedImage? { didSet { changeCount += 1 } }

    func string(forType type: String) -> String? { strings[type] }
    func data(forType type: String) -> Data? { type == PasteboardType.rtf ? rtfData : nil }
    func fileURLs() -> [URL] { files }
    func pastedImage() -> PastedImage? { image }
}

@MainActor
struct PasteboardWatcherTests {
    private let now = Date(timeIntervalSince1970: 2_000_000)

    private func tempDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("watcher-tests-\(UUID().uuidString)", isDirectory: true)
    }

    /// A watcher with its handler collecting items, already started.
    private func started(
        _ pasteboard: FakePasteboard,
        policy: ClipboardPolicy = ClipboardPolicy(),
        images: ClipboardImageStore? = nil
    ) -> (PasteboardWatcher, () -> [ClipboardItem]) {
        var collected: [ClipboardItem] = []
        let watcher = PasteboardWatcher(
            pasteboard: pasteboard,
            policy: { policy },
            imageStore: images ?? ClipboardImageStore(directory: tempDirectory()),
            now: { [now] in now },
            handler: { collected.append($0) }
        )
        watcher.start(interval: 0.5)
        return (watcher, { collected })
    }

    private func plainText(_ value: String) -> [String: String] {
        [PasteboardType.string: value]
    }

    // MARK: baseline and change detection

    @Test func testStartEmitsNothingForTheExistingContent() {
        let pasteboard = FakePasteboard()
        pasteboard.strings = plainText("already there")
        let (watcher, items) = started(pasteboard)
        watcher.poll()
        #expect(items().isEmpty)
        watcher.stop()
    }

    @Test func testOneEmissionPerChange() {
        let pasteboard = FakePasteboard()
        let (watcher, items) = started(pasteboard)
        pasteboard.strings = plainText("first")
        watcher.poll()
        watcher.poll()
        pasteboard.strings = plainText("second")
        watcher.poll()
        #expect(items().map(\.payload) == [.text("first"), .text("second")])
        watcher.stop()
    }

    @Test func testPollDoesNothingWhenStopped() {
        let pasteboard = FakePasteboard()
        let (watcher, items) = started(pasteboard)
        watcher.stop()
        pasteboard.strings = plainText("ignored")
        watcher.poll()
        #expect(items().isEmpty)
        #expect(!watcher.isRunning)
    }

    // MARK: skip rules

    @Test func testConcealedCopyIsSkipped() {
        let pasteboard = FakePasteboard()
        let (watcher, items) = started(pasteboard)
        pasteboard.types = [PasteboardType.string, ClipboardPolicy.concealedType]
        pasteboard.strings = plainText("hunter2")
        watcher.poll()
        #expect(items().isEmpty)
        watcher.stop()
    }

    @Test func testTransientCopyIsSkipped() {
        let pasteboard = FakePasteboard()
        let (watcher, items) = started(pasteboard)
        pasteboard.types = [PasteboardType.string, ClipboardPolicy.transientType]
        pasteboard.strings = plainText("temp")
        watcher.poll()
        #expect(items().isEmpty)
        watcher.stop()
    }

    @Test func testCopyFromAnIgnoredAppIsSkipped() {
        let pasteboard = FakePasteboard()
        pasteboard.sourceAppBundleID = "com.1password.1Password"
        var policy = ClipboardPolicy()
        policy.ignoredBundleIDs = ["com.1password.1password"]
        let (watcher, items) = started(pasteboard, policy: policy)
        pasteboard.strings = plainText("login")
        watcher.poll()
        #expect(items().isEmpty)
        watcher.stop()
    }

    @Test func testEmptyTextIsSkipped() {
        let pasteboard = FakePasteboard()
        let (watcher, items) = started(pasteboard)
        pasteboard.strings = plainText("")
        watcher.poll()
        #expect(items().isEmpty)
        watcher.stop()
    }

    // MARK: kinds and priority

    @Test func testPlainTextBecomesTextItem() {
        let pasteboard = FakePasteboard()
        let (watcher, items) = started(pasteboard)
        pasteboard.strings = plainText("hello")
        watcher.poll()
        let item = items().first
        #expect(item?.payload == .text("hello"))
        #expect(item?.sourceAppName == "Editor")
        #expect(item?.sourceAppBundleID == "com.example.editor")
        #expect(item?.createdAt == now)
        watcher.stop()
    }

    @Test func testRichTextBecomesRichTextWithPlainFallback() {
        let pasteboard = FakePasteboard()
        let (watcher, items) = started(pasteboard)
        pasteboard.rtfData = Data("{\\rtf1 styled}".utf8)
        pasteboard.strings = plainText("styled")
        watcher.poll()
        #expect(items().first?.payload == .richText(rtf: Data("{\\rtf1 styled}".utf8), plain: "styled"))
        watcher.stop()
    }

    @Test func testImageIsWrittenToDiskAsPNG() throws {
        let pasteboard = FakePasteboard()
        let images = ClipboardImageStore(directory: tempDirectory())
        let (watcher, items) = started(pasteboard, images: images)
        let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])
        pasteboard.image = PastedImage(png: png, width: 4, height: 3)
        watcher.poll()
        guard case .image(let fileName, let width, let height)? = items().first?.payload else {
            Issue.record("expected an image item")
            return
        }
        #expect(width == 4)
        #expect(height == 3)
        #expect(try images.data(forFileName: fileName) == png)
        watcher.stop()
    }

    @Test func testFileURLsBecomeFilesItem() {
        let pasteboard = FakePasteboard()
        let (watcher, items) = started(pasteboard)
        let file = URL(fileURLWithPath: "/Users/me/report.pdf")
        pasteboard.files = [file]
        watcher.poll()
        #expect(items().first?.payload == .files([file]))
        watcher.stop()
    }

    @Test func testFilesWinOverImageAndText() {
        let pasteboard = FakePasteboard()
        let (watcher, items) = started(pasteboard)
        let file = URL(fileURLWithPath: "/tmp/a.png")
        pasteboard.files = [file]
        pasteboard.image = PastedImage(png: Data([1]), width: 1, height: 1)
        pasteboard.strings = plainText("name")
        watcher.poll()
        #expect(items().first?.payload == .files([file]))
        watcher.stop()
    }

    @Test func testImageWinsOverText() {
        let pasteboard = FakePasteboard()
        let (watcher, items) = started(pasteboard)
        pasteboard.image = PastedImage(png: Data([1]), width: 1, height: 1)
        pasteboard.strings = plainText("caption")
        watcher.poll()
        #expect(items().first?.kind == .image)
        watcher.stop()
    }

    @Test func testLongTextIsCappedByPolicy() {
        let pasteboard = FakePasteboard()
        let (watcher, items) = started(pasteboard, policy: ClipboardPolicy(maxTextBytes: 4))
        pasteboard.strings = plainText("abcdefgh")
        watcher.poll()
        #expect(items().first?.payload == .text("abcd"))
        watcher.stop()
    }
}
