import Foundation
import Testing
@testable import UltraMacCore

struct ClipboardFormatTests {
    private let now = Date(timeIntervalSince1970: 6_000_000)

    private func item(_ payload: ClipboardPayload, app: String? = nil) -> ClipboardItem {
        ClipboardItem(payload: payload, sourceAppBundleID: nil, sourceAppName: app,
                      createdAt: now, lastUsedAt: now)
    }

    @Test func testFirstLineSkipsBlankLinesAndTrims() {
        #expect(ClipboardFormat.firstLine("\n   \r\n\t hello  \nworld") == "hello")
        #expect(ClipboardFormat.firstLine("one") == "one")
        #expect(ClipboardFormat.firstLine(" \n\n ") == "")
        #expect(ClipboardFormat.firstLine("") == "")
    }

    @Test func testRowTitles() {
        #expect(ClipboardFormat.title(for: item(.text("\n  hi\nthere"))) == "hi")
        #expect(ClipboardFormat.title(for: item(.text("   "))) == "Blank Text")
        #expect(ClipboardFormat.title(for: item(.image(fileName: "a", width: 1200, height: 800))) == "Image 1200 × 800")
        let files = [URL(fileURLWithPath: "/tmp/a.txt"), URL(fileURLWithPath: "/tmp/b.txt")]
        #expect(ClipboardFormat.title(for: item(.files(files))) == "a.txt, b.txt")
    }

    @Test func testSummaries() {
        #expect(ClipboardFormat.summary(for: item(.text("two words"))) == "9 characters, 2 words")
        #expect(ClipboardFormat.summary(for: item(.text("a"))) == "1 character, 1 word")
        #expect(ClipboardFormat.summary(for: item(.richText(rtf: Data(), plain: "a b\nc"))) == "5 characters, 3 words")
        #expect(ClipboardFormat.summary(for: item(.image(fileName: "a", width: 1200, height: 800))) == "1200 × 800 pixels")
        let file = URL(fileURLWithPath: "/tmp/a")
        #expect(ClipboardFormat.summary(for: item(.files([file]))) == "1 file")
        #expect(ClipboardFormat.summary(for: item(.files([file, file, file]))) == "3 files")
    }

    @Test func testCodeIsRecognised() {
        #expect(ClipboardFormat.looksLikeCode("#!/bin/sh\necho hi"))
        #expect(ClipboardFormat.looksLikeCode("func a() {\n    b()\n    c()\n}"))
        #expect(ClipboardFormat.looksLikeCode("a = 1;\nb = 2;\nc = 3;"))
    }

    @Test func testProseIsNotCode() {
        #expect(!ClipboardFormat.looksLikeCode("Dear Sam,\nSee you soon; bring cake.\nThanks"))
        #expect(!ClipboardFormat.looksLikeCode("if x {\n    y\nend"))
        #expect(!ClipboardFormat.looksLikeCode(""))
    }

    @Test func testPreviewIsCutAtTheLimit() {
        let short = ClipboardFormat.preview("abc", limit: 3)
        #expect(short.text == "abc")
        #expect(!short.isTruncated)
        let long = ClipboardFormat.preview("abcd", limit: 3)
        #expect(long.text == "abc")
        #expect(long.isTruncated)
        #expect(ClipboardFormat.preview(String(repeating: "x", count: 30_000)).text.count == 20_000)
    }

    @Test func testRelativeTime() {
        #expect(ClipboardFormat.relative(now.addingTimeInterval(-5), now: now) == "Just now")
        let older = ClipboardFormat.relative(now.addingTimeInterval(-120), now: now)
        #expect(older != "Just now")
        #expect(older.contains("2"))
    }

    @Test func testSubtitleNamesTheAppWhenKnown() {
        #expect(ClipboardFormat.subtitle(for: item(.text("a"), app: "Safari"), now: now) == "Safari · Just now")
        #expect(ClipboardFormat.subtitle(for: item(.text("a")), now: now) == "Just now")
    }
}
