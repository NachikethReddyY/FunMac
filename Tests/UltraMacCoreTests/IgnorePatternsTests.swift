import Testing
@testable import UltraMacCore

struct IgnorePatternsTests {
    @Test func testBlankLinesCommentsAndTrailingWhitespace() {
        let patterns = IgnorePatterns(lines: ["", "   ", "# a comment", "  # indented comment", "*.png   "])
        #expect(patterns.matches(relativePath: "shot.png"))
        #expect(patterns.matches(relativePath: "nested/shot.png"))
        #expect(!patterns.matches(relativePath: "shot.jpg"))
    }

    @Test func testBareNameMatchesAtAnyDepth() {
        let patterns = IgnorePatterns(lines: ["shot.png"])
        #expect(patterns.matches(relativePath: "shot.png"))
        #expect(patterns.matches(relativePath: "a/b/shot.png"))
        #expect(!patterns.matches(relativePath: "a/b/other.png"))
    }

    @Test func testLeadingSlashAnchorsToFolderRoot() {
        let patterns = IgnorePatterns(lines: ["/root.png"])
        #expect(patterns.matches(relativePath: "root.png"))
        #expect(!patterns.matches(relativePath: "sub/root.png"))
    }

    @Test func testPatternWithSlashIsRelativeToRoot() {
        let patterns = IgnorePatterns(lines: ["docs/*.png"])
        #expect(patterns.matches(relativePath: "docs/a.png"))
        #expect(!patterns.matches(relativePath: "other/docs/a.png"))
        #expect(!patterns.matches(relativePath: "docs/sub/a.png"))
    }

    @Test func testDoubleStarCrossesDirectories() {
        let patterns = IgnorePatterns(lines: ["assets/**/thumb.png"])
        #expect(patterns.matches(relativePath: "assets/thumb.png"))
        #expect(patterns.matches(relativePath: "assets/x/thumb.png"))
        #expect(patterns.matches(relativePath: "assets/x/y/thumb.png"))
        #expect(!patterns.matches(relativePath: "elsewhere/x/thumb.png"))
    }

    @Test func testSingleStarAndQuestionMarkStayInOneSegment() {
        let patterns = IgnorePatterns(lines: ["a?c.png", "docs/*.png"])
        #expect(patterns.matches(relativePath: "abc.png"))
        #expect(!patterns.matches(relativePath: "ab/c.png"))
        #expect(!patterns.matches(relativePath: "a/bc.png"))
        #expect(patterns.matches(relativePath: "docs/a.png"))
        #expect(!patterns.matches(relativePath: "docs/sub/a.png"))
    }

    @Test func testTrailingSlashMatchesFilesUnderDirectory() {
        let patterns = IgnorePatterns(lines: ["build/", "cache/tmp/"])
        #expect(patterns.matches(relativePath: "build/a.png"))
        #expect(patterns.matches(relativePath: "nested/build/a.png"))
        #expect(!patterns.matches(relativePath: "builder/a.png"))
        #expect(patterns.matches(relativePath: "cache/tmp/a.png"))
        #expect(!patterns.matches(relativePath: "cache/other/a.png"))
        #expect(!patterns.matches(relativePath: "build"))
    }

    @Test func testNegationUsesLastMatchingPattern() {
        let patterns = IgnorePatterns(lines: ["*.png", "!keep.png"])
        #expect(patterns.matches(relativePath: "shot.png"))
        #expect(!patterns.matches(relativePath: "keep.png"))
        #expect(!patterns.matches(relativePath: "nested/keep.png"))

        let reordered = IgnorePatterns(lines: ["!keep.png", "*.png"])
        #expect(reordered.matches(relativePath: "keep.png"))
    }

    @Test func testNegationCanReincludeFileInsideIgnoredDirectory() {
        let patterns = IgnorePatterns(lines: ["build/", "!build/keep.png"])
        #expect(patterns.matches(relativePath: "build/a.png"))
        #expect(!patterns.matches(relativePath: "build/keep.png"))
    }

    @Test func testEmptyPatternSetMatchesNothing() {
        #expect(!IgnorePatterns(lines: []).matches(relativePath: "shot.png"))
        #expect(!IgnorePatterns(lines: ["# only a comment"]).matches(relativePath: "shot.png"))
    }
}
