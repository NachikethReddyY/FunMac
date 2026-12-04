import Foundation
import Testing
@testable import UltraMacCore

struct WritingTypesTests {
    @Test func touchesBothEnds() {
        let span = TextSpan(location: 3, length: 4)
        #expect(span.end == 7)
        #expect(span.touches(3))
        #expect(span.touches(7))
        #expect(!span.touches(2))
        #expect(!span.touches(8))
    }

    @Test func intersectsNeedsASharedUnit() {
        let span = TextSpan(location: 3, length: 4)
        #expect(span.intersects(TextSpan(location: 6, length: 2)))
        #expect(!span.intersects(TextSpan(location: 7, length: 2)))
        #expect(!span.intersects(TextSpan(location: 0, length: 3)))
        #expect(!span.intersects(TextSpan(location: 4, length: 0)))
        #expect(!TextSpan(location: 4, length: 0).intersects(span))
    }

    @Test func shiftedMovesOnlyTheLocation() {
        #expect(TextSpan(location: 3, length: 4).shifted(by: -2) == TextSpan(location: 1, length: 4))
        #expect(TextSpan(NSRange(location: 3, length: 4)).nsRange == NSRange(location: 3, length: 4))
    }

    @Test func tonesHaveTitlesAndSymbols() {
        #expect(RewriteTone.allCases.map(\.title)
            == ["Proofread", "Clearer", "Shorter", "Friendlier", "More Formal", "More Confident"])
        #expect(RewriteTone.allCases.map(\.symbol)
            == ["checkmark.circle", "lightbulb", "arrow.down.right.and.arrow.up.left", "face.smiling", "briefcase", "bolt"])
    }

    @Test func settingsRoundTrip() throws {
        var settings = WritingSettings()
        settings.underlineAsYouType = false
        settings.underlineSpelling = false
        settings.underlineGrammar = false
        settings.excludedBundleIDs = ["com.example.app"]
        settings.defaultTone = .formal
        settings.debounceMilliseconds = 1_200
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(WritingSettings.self, from: data) == settings)
    }

    @Test func emptyObjectDecodesToDefaults() throws {
        let decoded = try JSONDecoder().decode(WritingSettings.self, from: Data("{}".utf8))
        #expect(decoded == WritingSettings())
        #expect(decoded.underlineAsYouType)
        #expect(decoded.defaultTone == .clearer)
        #expect(decoded.debounceMilliseconds == 700)
    }

    @Test func unknownToneFallsBackToTheDefault() throws {
        let data = Data(#"{"defaultTone":"pirate","underlineGrammar":false}"#.utf8)
        let decoded = try JSONDecoder().decode(WritingSettings.self, from: data)
        #expect(decoded.defaultTone == .clearer)
        #expect(!decoded.underlineGrammar)
    }
}
