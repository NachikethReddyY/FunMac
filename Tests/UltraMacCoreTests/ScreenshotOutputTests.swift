import Foundation
import Testing
@testable import UltraMacCore

@MainActor
struct ScreenshotOutputTests {
    @Test func testFileNameUsesLocalDateAndTime() {
        // 2026-11-30 14:05:09 UTC, read in UTC so the test is timezone-independent.
        let date = Date(timeIntervalSince1970: 1_796_047_509)
        let name = ScreenshotOutput.fileName(for: date, timeZone: TimeZone(identifier: "UTC")!)
        #expect(name == "Ultra Mac Screenshot 2026-11-30 at 14.05.09.png")
    }

    @Test func testFileNameIsPNG() {
        #expect(ScreenshotOutput.fileName(for: Date()).hasSuffix(".png"))
    }
}

@MainActor
struct ScreenshotFolderTests {
    @Test func testUsesThePreferredFolderWhenItExists() {
        let url = ScreenshotOutput.screenshotFolder(preferred: "/Users/me/Shots", exists: { $0 == "/Users/me/Shots" })
        #expect(url.path == "/Users/me/Shots")
    }

    @Test func testFallsBackToDesktopWhenThePreferenceIsMissing() {
        let url = ScreenshotOutput.screenshotFolder(preferred: nil, exists: { _ in true })
        #expect(url.lastPathComponent == "Desktop")
    }

    @Test func testFallsBackToDesktopWhenTheFolderDoesNotExist() {
        let url = ScreenshotOutput.screenshotFolder(preferred: "/gone", exists: { _ in false })
        #expect(url.lastPathComponent == "Desktop")
    }

    @Test func testExpandsTildeInThePreference() {
        let url = ScreenshotOutput.screenshotFolder(preferred: "~/Shots", exists: { $0.hasSuffix("/Shots") })
        #expect(!url.path.hasPrefix("~"))
        #expect(url.lastPathComponent == "Shots")
    }

    @Test func testSavedScreenshotIsTaggedLikeMacOS() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tag-tests-\(UUID().uuidString)", isDirectory: true)
        let url = try ScreenshotOutput.save(png: Data([0x89, 0x50, 0x4E, 0x47]), to: directory)
        #expect(ScreenshotOutput.isTaggedAsScreenCapture(url))
    }

    @Test func testUntaggedFileIsNotAScreenshot() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("plain-\(UUID().uuidString).png")
        try Data([1]).write(to: url)
        #expect(!ScreenshotOutput.isTaggedAsScreenCapture(url))
    }
}
