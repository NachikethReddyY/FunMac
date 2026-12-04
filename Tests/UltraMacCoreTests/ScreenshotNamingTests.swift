import Foundation
import Testing
@testable import UltraMacCore

struct ScreenshotNamingTests {
    private let date = Date(timeIntervalSince1970: 1_796_047_509)  // 2026-11-30 in UTC
    private var utc: TimeZone { TimeZone(identifier: "UTC")! }

    @Test func testNameFollowsTheChosenFormat() {
        let name = ScreenshotNaming.fileName(
            date: date, appName: "Safari", summary: "Quarterly Budget Review", fileExtension: "png", timeZone: utc
        )
        #expect(name == "20261130_Safari_Quarterly Budget Review.png")
    }

    @Test func testUnsafeCharactersAreReplaced() {
        #expect(ScreenshotNaming.summaryWords("Q3: Budget/Plan?") == "Q3 Budget Plan")
    }

    @Test func testPlaceholdersAndTimesAreRemoved() {
        #expect(ScreenshotNaming.summaryWords("Search-Results at [time]") == "Search Results at")
        #expect(ScreenshotNaming.summaryWords("Budget Review 14:05") == "Budget Review")
    }

    @Test func testSummaryIsCutToFourWords() {
        #expect(ScreenshotNaming.summaryWords("one two three four five six") == "one two three four")
    }

    @Test func testMissingPartsFallBack() {
        let name = ScreenshotNaming.fileName(date: date, appName: nil, summary: "  ", fileExtension: "jpg", timeZone: utc)
        #expect(name == "20261130_Screen_Screenshot.jpg")
    }

    @Test func testAppNameIsSanitizedAndCut() {
        let long = String(repeating: "A", count: 80)
        #expect(ScreenshotNaming.sanitized(long, limit: 30)?.count == 30)
        #expect(ScreenshotNaming.sanitized("Code: Nightly", limit: 30) == "Code Nightly")
    }
}

struct LocalSummarizerTests {
    @Test func testEmptyTextGivesNoTitleWithoutCallingTheModel() async throws {
        #expect(try await LocalSummarizer.summarize("   \n  ") == nil)
    }

    @Test func testStatusHasAMessageForEveryState() {
        let all: [LocalModelStatus] = [.available, .notEnabled, .notEligible, .notReady, .unsupportedSystem]
        for status in all {
            #expect(!status.message.isEmpty)
        }
    }
}
