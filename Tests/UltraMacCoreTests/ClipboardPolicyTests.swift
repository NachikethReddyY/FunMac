import Foundation
import Testing
@testable import UltraMacCore

struct ClipboardPolicyTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)
    private let day: TimeInterval = 86_400

    private func item(
        _ text: String,
        pinned: Bool = false,
        lastUsedDaysAgo: Double = 0,
        source: String? = nil
    ) -> ClipboardItem {
        ClipboardItem(
            payload: .text(text),
            sourceAppBundleID: source,
            sourceAppName: nil,
            createdAt: now.addingTimeInterval(-lastUsedDaysAgo * day),
            lastUsedAt: now.addingTimeInterval(-lastUsedDaysAgo * day),
            pinned: pinned
        )
    }

    // MARK: shouldIgnore

    @Test func testConcealedTypeIsAlwaysIgnored() {
        let policy = ClipboardPolicy()
        #expect(policy.shouldIgnore(sourceAppBundleID: "com.example", pasteboardTypes: [ClipboardPolicy.concealedType]))
    }

    @Test func testTransientTypeIsAlwaysIgnored() {
        let policy = ClipboardPolicy()
        #expect(policy.shouldIgnore(sourceAppBundleID: nil, pasteboardTypes: ["public.utf8-plain-text", ClipboardPolicy.transientType]))
    }

    @Test func testOwnWriteIsAlwaysIgnored() {
        let policy = ClipboardPolicy()
        #expect(policy.shouldIgnore(sourceAppBundleID: nil, pasteboardTypes: [ClipboardPolicy.ownWriteType]))
    }

    @Test func testIgnoredTypeFromSettingsIsIgnored() {
        var policy = ClipboardPolicy()
        policy.ignoredTypes = ["com.example.secret"]
        #expect(policy.shouldIgnore(sourceAppBundleID: nil, pasteboardTypes: ["com.example.secret"]))
    }

    @Test func testOrdinaryCopyIsNotIgnored() {
        let policy = ClipboardPolicy()
        #expect(!policy.shouldIgnore(sourceAppBundleID: "com.apple.Notes", pasteboardTypes: ["public.utf8-plain-text"]))
    }

    @Test func testIgnoredBundleIDMatchesCaseInsensitively() {
        var policy = ClipboardPolicy()
        policy.ignoredBundleIDs = ["com.1password.1Password"]
        #expect(policy.shouldIgnore(sourceAppBundleID: "COM.1PASSWORD.1PASSWORD", pasteboardTypes: []))
    }

    @Test func testNilSourceAppIsAllowed() {
        var policy = ClipboardPolicy()
        policy.ignoredBundleIDs = ["com.example.app"]
        #expect(!policy.shouldIgnore(sourceAppBundleID: nil, pasteboardTypes: []))
    }

    // MARK: cappedText

    @Test func testShortTextIsUnchanged() {
        let policy = ClipboardPolicy(maxTextBytes: 100)
        #expect(policy.cappedText("hello") == "hello")
    }

    @Test func testLongTextIsCutToByteLimit() {
        let policy = ClipboardPolicy(maxTextBytes: 5)
        let capped = policy.cappedText("abcdefgh")
        #expect(capped == "abcde")
        #expect(capped.utf8.count <= 5)
    }

    @Test func testCapNeverSplitsAMultibyteCharacter() {
        // "é" is two bytes; a 3-byte cap must keep "é" and drop the rest whole.
        let policy = ClipboardPolicy(maxTextBytes: 3)
        #expect(policy.cappedText("éééé") == "é")
    }

    // MARK: trim

    @Test func testTrimKeepsItemsUnderTheLimit() {
        let policy = ClipboardPolicy(retentionLimit: 3, retentionDays: nil)
        let items = [item("a"), item("b"), item("c")]
        #expect(policy.trim(items, now: now).count == 3)
    }

    @Test func testTrimDropsOldestUnpinnedPastTheLimit() {
        let policy = ClipboardPolicy(retentionLimit: 2, retentionDays: nil)
        let newest = item("new", lastUsedDaysAgo: 0)
        let middle = item("mid", lastUsedDaysAgo: 1)
        let oldest = item("old", lastUsedDaysAgo: 2)
        let kept = policy.trim([oldest, newest, middle], now: now)
        #expect(kept.map(\.payload) == [newest.payload, middle.payload])
    }

    @Test func testTrimKeepsPinnedItemsEvenPastTheLimit() {
        let policy = ClipboardPolicy(retentionLimit: 1, retentionDays: nil)
        let pinnedOld = item("pinned", pinned: true, lastUsedDaysAgo: 30)
        let newest = item("new", lastUsedDaysAgo: 0)
        let older = item("older", lastUsedDaysAgo: 1)
        let kept = policy.trim([pinnedOld, newest, older], now: now)
        #expect(kept.map(\.payload) == [pinnedOld.payload, newest.payload])
    }

    @Test func testTrimDropsUnpinnedItemsOlderThanRetentionDays() {
        let policy = ClipboardPolicy(retentionLimit: 100, retentionDays: 14)
        let fresh = item("fresh", lastUsedDaysAgo: 13)
        let stale = item("stale", lastUsedDaysAgo: 15)
        let kept = policy.trim([fresh, stale], now: now)
        #expect(kept.map(\.payload) == [fresh.payload])
    }

    @Test func testTrimNeverDropsPinnedItemsForAge() {
        let policy = ClipboardPolicy(retentionLimit: 100, retentionDays: 14)
        let pinnedStale = item("pinned", pinned: true, lastUsedDaysAgo: 400)
        #expect(policy.trim([pinnedStale], now: now).count == 1)
    }

    // MARK: duplicates

    @Test func testSamePayloadAsMostRecentIsDuplicate() {
        let policy = ClipboardPolicy()
        let recent = item("same")
        #expect(policy.isDuplicateOfMostRecent(item("same"), recent: recent))
    }

    @Test func testDifferentPayloadIsNotDuplicate() {
        let policy = ClipboardPolicy()
        #expect(!policy.isDuplicateOfMostRecent(item("b"), recent: item("a")))
    }

    @Test func testNoRecentItemIsNotDuplicate() {
        let policy = ClipboardPolicy()
        #expect(!policy.isDuplicateOfMostRecent(item("a"), recent: nil))
    }
}
