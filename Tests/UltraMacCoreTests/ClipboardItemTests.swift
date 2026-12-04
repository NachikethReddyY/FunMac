import Foundation
import Testing
@testable import UltraMacCore

struct ClipboardItemTests {
    private func make(_ payload: ClipboardPayload, app: String? = nil) -> ClipboardItem {
        ClipboardItem(
            payload: payload,
            sourceAppBundleID: nil,
            sourceAppName: app,
            createdAt: Date(timeIntervalSince1970: 0),
            lastUsedAt: Date(timeIntervalSince1970: 0),
            pinned: false
        )
    }

    @Test func testKindFollowsPayload() {
        #expect(make(.text("a")).kind == .text)
        #expect(make(.richText(rtf: Data(), plain: "a")).kind == .richText)
        #expect(make(.image(fileName: "x.png", width: 1, height: 1)).kind == .image)
        #expect(make(.files([URL(fileURLWithPath: "/tmp/a.txt")])).kind == .file)
    }

    @Test func testTextSearchTextIsTheText() {
        #expect(make(.text("hello world")).searchText.contains("hello world"))
    }

    @Test func testRichTextSearchTextIsThePlainText() {
        let item = make(.richText(rtf: Data("{\\rtf1}".utf8), plain: "styled words"))
        #expect(item.searchText.contains("styled words"))
    }

    @Test func testFileSearchTextIncludesFileNames() {
        let item = make(.files([URL(fileURLWithPath: "/Users/me/Notes/report.pdf")]))
        #expect(item.searchText.contains("report.pdf"))
    }

    @Test func testSearchTextIncludesSourceAppName() {
        let item = make(.text("copied"), app: "Safari")
        #expect(item.searchText.contains("Safari"))
    }

    @Test func testPayloadRoundTripsThroughJSON() throws {
        let original = make(.files([URL(fileURLWithPath: "/tmp/a.txt")]))
        let data = try JSONEncoder().encode(original.payload)
        let decoded = try JSONDecoder().decode(ClipboardPayload.self, from: data)
        #expect(decoded == original.payload)
    }
}
