import CoreGraphics
import Foundation
import Testing
@testable import UltraMacCore

@MainActor
struct ClipboardPasterTests {
    private let now = Date(timeIntervalSince1970: 3_000_000)

    private func item(_ payload: ClipboardPayload) -> ClipboardItem {
        ClipboardItem(payload: payload, sourceAppBundleID: nil, sourceAppName: nil,
                      createdAt: now, lastUsedAt: now)
    }

    private func imageStore() -> ClipboardImageStore {
        ClipboardImageStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("paster-tests-\(UUID().uuidString)", isDirectory: true))
    }

    /// Records what would have been written and every key press posted.
    private final class Recorder {
        var written: [[(type: String, data: Data)]] = []
        var keys: [(CGKeyCode, CGEventFlags)] = []
        var trustRequests = 0
    }

    private func paster(
        trusted: Bool,
        images: ClipboardImageStore,
        recorder: Recorder
    ) -> ClipboardPaster {
        ClipboardPaster(
            imageStore: images,
            writer: { recorder.written.append($0) },
            trusted: { trusted },
            requestTrust: { recorder.trustRequests += 1 },
            postKey: { recorder.keys.append(($0, $1)) }
        )
    }

    private func types(_ representations: [(type: String, data: Data)]) -> [String] {
        representations.map(\.type)
    }

    // MARK: representations per kind

    @Test func testTextWritesPlainString() {
        let reps = ClipboardPaster.representations(for: item(.text("hello")), imageStore: imageStore())
        #expect(types(reps).contains(PasteboardType.string))
        #expect(reps.first { $0.type == PasteboardType.string }?.data == Data("hello".utf8))
    }

    @Test func testRichTextWritesRTFAndPlainString() {
        let rtf = Data("{\\rtf1 hi}".utf8)
        let reps = ClipboardPaster.representations(
            for: item(.richText(rtf: rtf, plain: "hi")), imageStore: imageStore()
        )
        #expect(reps.first { $0.type == PasteboardType.rtf }?.data == rtf)
        #expect(reps.first { $0.type == PasteboardType.string }?.data == Data("hi".utf8))
    }

    @Test func testImageWritesThePNGBytesFromDisk() throws {
        let images = imageStore()
        let png = Data([0x89, 0x50, 0x4E, 0x47, 9])
        let name = try images.writePNG(png)
        let reps = ClipboardPaster.representations(
            for: item(.image(fileName: name, width: 1, height: 1)), imageStore: images
        )
        #expect(reps.first { $0.type == PasteboardType.png }?.data == png)
    }

    @Test func testFilesWriteTheFileURL() {
        let file = URL(fileURLWithPath: "/tmp/report.pdf")
        let reps = ClipboardPaster.representations(for: item(.files([file])), imageStore: imageStore())
        #expect(reps.first { $0.type == PasteboardType.fileURL }?.data == Data(file.absoluteString.utf8))
    }

    @Test func testEveryWriteCarriesTheOwnWriteMarker() {
        let reps = ClipboardPaster.representations(for: item(.text("x")), imageStore: imageStore())
        #expect(types(reps).contains(ClipboardPolicy.ownWriteType))
    }

    // MARK: plain text

    private func plain(_ payload: ClipboardPayload, images: ClipboardImageStore? = nil) -> [(type: String, data: Data)] {
        ClipboardPaster.representations(for: item(payload), imageStore: images ?? imageStore(), asPlainText: true)
    }

    @Test func testPlainRichTextWritesOnlyTheString() {
        let reps = plain(.richText(rtf: Data("{\\rtf1 hi}".utf8), plain: "hi"))
        #expect(types(reps) == [PasteboardType.string, ClipboardPolicy.ownWriteType])
        #expect(reps.first?.data == Data("hi".utf8))
    }

    @Test func testPlainFilesWriteTheirPathsOnePerLine() {
        let reps = plain(.files([URL(fileURLWithPath: "/tmp/a.txt"), URL(fileURLWithPath: "/tmp/b c.txt")]))
        #expect(types(reps) == [PasteboardType.string, ClipboardPolicy.ownWriteType])
        #expect(reps.first?.data == Data("/tmp/a.txt\n/tmp/b c.txt".utf8))
    }

    @Test func testPlainTextIgnoresImages() throws {
        let images = imageStore()
        let name = try images.writePNG(Data([1, 2]))
        let reps = plain(.image(fileName: name, width: 1, height: 1), images: images)
        #expect(types(reps) == [PasteboardType.png, ClipboardPolicy.ownWriteType])
    }

    @Test func testPlainPasteWritesAndPostsCommandV() {
        let recorder = Recorder()
        let paste = paster(trusted: true, images: imageStore(), recorder: recorder)
        _ = paste.paste(item(.richText(rtf: Data([1]), plain: "hi")), asPlainText: true)
        #expect(recorder.written.first.map(types) == [PasteboardType.string, ClipboardPolicy.ownWriteType])
        #expect(recorder.keys.count == 1)
    }

    // MARK: paste behaviour

    @Test func testTrustedPasteWritesThenPostsCommandV() {
        let recorder = Recorder()
        let paste = paster(trusted: true, images: imageStore(), recorder: recorder)
        let outcome = paste.paste(item(.text("hi")))
        #expect(outcome == .pastedAutomatically)
        #expect(recorder.written.count == 1)
        #expect(recorder.keys.count == 1)
        #expect(recorder.keys.first?.0 == 9)
        #expect(recorder.keys.first?.1.contains(.maskCommand) == true)
        #expect(recorder.trustRequests == 0)
    }

    @Test func testUntrustedPasteCopiesOnlyAndRequestsTrust() {
        let recorder = Recorder()
        let paste = paster(trusted: false, images: imageStore(), recorder: recorder)
        let outcome = paste.paste(item(.text("hi")))
        #expect(outcome == .copiedOnly)
        #expect(recorder.written.count == 1)
        #expect(recorder.keys.isEmpty)
        #expect(recorder.trustRequests == 1)
    }

    @Test func testUntrustedPasteWithoutPromptDoesNotRequestTrust() {
        let recorder = Recorder()
        let paste = paster(trusted: false, images: imageStore(), recorder: recorder)
        _ = paste.paste(item(.text("hi")), promptForAccessibility: false)
        #expect(recorder.trustRequests == 0)
    }

    @Test func testWriteAloneNeverPostsAKey() {
        let recorder = Recorder()
        let paste = paster(trusted: true, images: imageStore(), recorder: recorder)
        paste.write(item(.text("hi")))
        #expect(recorder.written.count == 1)
        #expect(recorder.keys.isEmpty)
    }
}
