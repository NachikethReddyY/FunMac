import Testing
@testable import UltraMacCore

struct StepDSLTests {
    private func parsed(_ text: String) throws -> [Step] {
        try StepDSL.parse(text).get()
    }

    private func expectFailure(_ text: String, containing token: String) {
        switch StepDSL.parse(text) {
        case .success:
            Issue.record("Expected a parse failure for \(text)")
        case .failure(let error):
            #expect(error.message.localizedCaseInsensitiveContains(token))
            #expect(error.description == error.message)
        }
    }

    @Test func testCanonicalFormatAndRoundTrip() throws {
        let steps: [Step] = [
            .convert(.png),
            .optimise(.nearLossless),
            .downscale(maxLongEdge: 2048),
            .stripMetadata,
        ]
        let text = StepDSL.format(steps)
        #expect(text == "convert png | optimise near-lossless | downscale 2048 | strip")

        let parsedSteps = try parsed(text)
        #expect(parsedSteps == steps)
        #expect(StepDSL.format(parsedSteps) == text)
        #expect(StepDSL.format([]) == "")
    }

    @Test func testEmptyTextParsesToNoSteps() throws {
        #expect(try parsed("") == [])
        #expect(try parsed("   \n\t ") == [])
    }

    @Test func testParseIsCaseInsensitiveAndWhitespaceTolerant() throws {
        let steps = try parsed("  CONVERT  jpeg | Optimise   SMALLER | downscale  640 | STRIP ")
        #expect(steps == [
            .convert(.jpeg),
            .optimise(.smaller),
            .downscale(maxLongEdge: 640),
            .stripMetadata,
        ])
        #expect(try parsed("optimise") == [.optimise(.nearLossless)])
        #expect(try parsed("convert heic") == [.convert(.heic)])
    }

    @Test func testInvalidStepsNameTheBadToken() {
        expectFailure("frobnicate", containing: "frobnicate")
        expectFailure("convert", containing: "convert")
        expectFailure("convert gif", containing: "gif")
        expectFailure("convert png heic", containing: "heic")
        expectFailure("optimise smaller extra", containing: "extra")
        expectFailure("optimise loud", containing: "loud")
        expectFailure("downscale", containing: "downscale")
        expectFailure("downscale 0", containing: "0")
        expectFailure("downscale -5", containing: "-5")
        expectFailure("downscale abc", containing: "abc")
        expectFailure("downscale 12 px", containing: "px")
        expectFailure("strip metadata", containing: "metadata")
        expectFailure("convert png |", containing: "|")
    }
}
