import CoreGraphics
import CoreImage
import Foundation
import Testing
@testable import UltraMacCore

struct OCRTextTests {
    /// A line whose box starts at `x`, `y` (bottom-left origin, 0...1).
    private func line(_ text: String, x: CGFloat, y: CGFloat, height: CGFloat = 0.05) -> TextLine {
        TextLine(text: text, box: CGRect(x: x, y: y, width: 0.3, height: height))
    }

    @Test func outOfOrderLinesComeBackTopToBottom() {
        let lines = [
            line("Third", x: 0.1, y: 0.1),
            line("First", x: 0.1, y: 0.8),
            line("Second", x: 0.1, y: 0.45),
        ]
        let ordered = OCRText.readingOrder(lines).map(\.text)
        #expect(ordered == ["First", "Second", "Third"])
    }

    @Test func linesOnTheSameRowAreLeftToRight() {
        // "Right" is listed first and "Left" sits a little higher, within half a line.
        let lines = [
            line("Right", x: 0.6, y: 0.5),
            line("Below", x: 0.1, y: 0.2),
            line("Left", x: 0.1, y: 0.505),
        ]
        let ordered = OCRText.readingOrder(lines).map(\.text)
        #expect(ordered == ["Left", "Right", "Below"])
    }

    @Test func twoColumnsReadAcrossEachRow() {
        // Rows are grouped before columns, so each row reads across. Columns are not
        // detected as separate blocks.
        let lines = [
            line("B2", x: 0.55, y: 0.6),
            line("A2", x: 0.05, y: 0.6),
            line("B1", x: 0.55, y: 0.8),
            line("A1", x: 0.05, y: 0.8),
        ]
        let ordered = OCRText.readingOrder(lines).map(\.text)
        #expect(ordered == ["A1", "B1", "A2", "B2"])
    }

    @Test func emptyAndSingleLineInputsAreUnchanged() {
        #expect(OCRText.readingOrder([]).isEmpty)
        #expect(OCRText.readingOrder([line("Only", x: 0, y: 0.5)]).map(\.text) == ["Only"])
    }

    @Test func textAndCodesAreSeparatedByABlankLine() {
        let result = OCRResult(
            lines: [line("Hello", x: 0.1, y: 0.8), line("World", x: 0.1, y: 0.6)],
            codes: ["https://example.com"]
        )
        #expect(OCRText.text(result) == "Hello\nWorld\n\nhttps://example.com")
    }

    @Test func onlyOneCodeReturnsTheBarePayload() {
        let result = OCRResult(lines: [], codes: ["https://example.com"])
        #expect(OCRText.text(result) == "https://example.com")
    }

    @Test func severalCodesWithoutTextAreOnePerLine() {
        let result = OCRResult(lines: [], codes: ["first", "second"])
        #expect(OCRText.text(result) == "first\nsecond")
    }

    @Test func emptyResultIsAnEmptyString() {
        #expect(OCRText.text(OCRResult(lines: [], codes: [])).isEmpty)
    }

    /// Draws a QR code with a white quiet zone, the way it appears on screen.
    private static func qrImage(for payload: String) -> CGImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(payload.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let code = CIContext().createCGImage(scaled, from: scaled.extent),
              let context = CGContext(
                  data: nil, width: 400, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
        context.interpolationQuality = .none
        context.draw(code, in: CGRect(x: 40, y: 40, width: 320, height: 320))
        return context.makeImage()
    }

    @Test func qrCodeIsReadAsACode() async throws {
        let payload = "https://example.com/ultra-mac"
        let image = try #require(Self.qrImage(for: payload))
        let result = try await TextRecognizer.recognize(in: image)
        #expect(result.codes == [payload])
    }
}
