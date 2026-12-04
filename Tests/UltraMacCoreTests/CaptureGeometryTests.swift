import CoreGraphics
import Testing
@testable import UltraMacCore

struct CaptureGeometryTests {
    @Test func testRectNormalizesDragInAnyDirection() {
        let rect = CaptureGeometry.rect(from: CGPoint(x: 50, y: 40), to: CGPoint(x: 10, y: 5))
        #expect(rect == CGRect(x: 10, y: 5, width: 40, height: 35))
    }

    @Test func testClampKeepsRectInsideBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        let clamped = CaptureGeometry.clamp(CGRect(x: 90, y: 90, width: 50, height: 50), to: bounds)
        #expect(clamped == CGRect(x: 90, y: 90, width: 10, height: 10))
    }

    @Test func testClampOfRectOutsideBoundsIsEmpty() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        #expect(CaptureGeometry.clamp(CGRect(x: 200, y: 200, width: 10, height: 10), to: bounds) == .zero)
    }

    @Test func testFlipConvertsBottomLeftToTopLeftOrigin() {
        // A 100-point-tall screen: a rect 10 points above the bottom, 20 tall,
        // sits 70 points down from the top.
        let flipped = CaptureGeometry.flipToTopLeft(CGRect(x: 5, y: 10, width: 30, height: 20), screenHeight: 100)
        #expect(flipped == CGRect(x: 5, y: 70, width: 30, height: 20))
    }

    @Test func testPixelSizeScalesWithBackingScale() {
        let size = CaptureGeometry.pixelSize(for: CGRect(x: 0, y: 0, width: 100.5, height: 50), scale: 2)
        #expect(size.width == 201)
        #expect(size.height == 100)
    }

    @Test func testPixelSizeIsNeverZero() {
        let size = CaptureGeometry.pixelSize(for: CGRect(x: 0, y: 0, width: 0.2, height: 0.2), scale: 1)
        #expect(size.width == 1)
        #expect(size.height == 1)
    }

    @Test func testGuideLinesSpanTheWholeBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 100)
        let guides = CaptureGeometry.guideLines(through: CGPoint(x: 60, y: 30), in: bounds)
        #expect(guides.horizontal.from == CGPoint(x: 0, y: 30))
        #expect(guides.horizontal.to == CGPoint(x: 200, y: 30))
        #expect(guides.vertical.from == CGPoint(x: 60, y: 0))
        #expect(guides.vertical.to == CGPoint(x: 60, y: 100))
    }

    @Test func testSmallDragIsNotAcceptedAsASelection() {
        #expect(!CaptureGeometry.isLargeEnough(CGRect(x: 0, y: 0, width: 2, height: 300)))
        #expect(CaptureGeometry.isLargeEnough(CGRect(x: 0, y: 0, width: 10, height: 10)))
    }
}

struct WindowPickerTests {
    private func window(_ id: UInt32, _ frame: CGRect, layer: Int = 0) -> WindowCandidate {
        WindowCandidate(id: id, frame: frame, title: "w\(id)", ownerName: "app", layer: layer)
    }

    @Test func testPicksTheFrontmostWindowUnderThePoint() {
        let windows = [
            window(1, CGRect(x: 0, y: 0, width: 100, height: 100)),
            window(2, CGRect(x: 0, y: 0, width: 500, height: 500)),
        ]
        #expect(WindowPicker.window(at: CGPoint(x: 50, y: 50), in: windows)?.id == 1)
    }

    @Test func testSkipsNonNormalLayers() {
        let windows = [
            window(1, CGRect(x: 0, y: 0, width: 100, height: 100), layer: 25),
            window(2, CGRect(x: 0, y: 0, width: 100, height: 100)),
        ]
        #expect(WindowPicker.window(at: CGPoint(x: 50, y: 50), in: windows)?.id == 2)
    }

    @Test func testSkipsTinyWindows() {
        let windows = [window(1, CGRect(x: 0, y: 0, width: 10, height: 10))]
        #expect(WindowPicker.window(at: CGPoint(x: 5, y: 5), in: windows) == nil)
    }

    @Test func testNilWhenNothingIsUnderThePoint() {
        let windows = [window(1, CGRect(x: 0, y: 0, width: 100, height: 100))]
        #expect(WindowPicker.window(at: CGPoint(x: 500, y: 500), in: windows) == nil)
    }
}

struct ScrollStitcherTests {
    /// Rows are signatures; a frame is a slice of a longer "page" of row ids.
    private func page(_ range: Range<UInt64>) -> [UInt64] { Array(range) }

    @Test func testFindsTheOverlapAfterScrolling() {
        // Previous frame shows rows 0..<10; after scrolling 4 rows the next
        // frame shows rows 4..<14. The overlap is rows 4..<10 (6 rows).
        let previous = page(0..<10)
        let next = page(4..<14)
        #expect(ScrollStitcher.overlap(previous: previous, next: next, minimumOverlap: 3) == 6)
    }

    @Test func testIdenticalFramesOverlapFully() {
        let frame = page(0..<10)
        #expect(ScrollStitcher.overlap(previous: frame, next: frame, minimumOverlap: 3) == 10)
    }

    @Test func testNoOverlapReturnsNil() {
        #expect(ScrollStitcher.overlap(previous: page(0..<10), next: page(50..<60), minimumOverlap: 3) == nil)
    }

    @Test func testShortOverlapBelowMinimumIsRejected() {
        // Only rows 9 match (one row), below the minimum of 3.
        #expect(ScrollStitcher.overlap(previous: page(0..<10), next: page(9..<19), minimumOverlap: 3) == nil)
    }

    @Test func testNewRowsAreTheTailAfterTheOverlap() {
        let previous = page(0..<10)
        let next = page(4..<14)
        let overlap = ScrollStitcher.overlap(previous: previous, next: next, minimumOverlap: 3)
        #expect(overlap.map { Array(next[$0...]) } == [10, 11, 12, 13])
    }
}

struct SensitiveDataDetectorTests {
    @Test func testFindsAnEmailAddress() {
        #expect(SensitiveDataDetector.kinds(in: "mail me at jane.doe@example.com today") == [.email])
    }

    @Test func testFindsAValidCardNumberWithSpaces() {
        // 4111 1111 1111 1111 is a standard test number that passes Luhn.
        #expect(SensitiveDataDetector.kinds(in: "card 4111 1111 1111 1111") == [.creditCard])
    }

    @Test func testIgnoresDigitRunsThatFailLuhn() {
        #expect(SensitiveDataDetector.kinds(in: "order 4111 1111 1111 1112").isEmpty)
    }

    @Test func testFindsCommonAPIKeyShapes() {
        #expect(SensitiveDataDetector.kinds(in: "key sk-abcdefghijklmnop1234") == [.apiKey])
        #expect(SensitiveDataDetector.kinds(in: "AKIAABCDEFGHIJKLMNOP") == [.apiKey])
        #expect(SensitiveDataDetector.kinds(in: "token ghp_abcdefghijklmnopqrstuvwxyz0123") == [.apiKey])
    }

    @Test func testOrdinaryTextIsNotSensitive() {
        #expect(!SensitiveDataDetector.containsSensitive("Meeting notes for Tuesday, 3 items"))
    }
}

struct AnnotationDocumentTests {
    @Test func testAddAndUndo() {
        var document = AnnotationDocument()
        document.add(.rectangle(CGRect(x: 0, y: 0, width: 5, height: 5)))
        document.add(.arrow(from: .zero, to: CGPoint(x: 9, y: 9)))
        #expect(document.annotations.count == 2)
        document.undo()
        #expect(document.annotations.count == 1)
        document.undo()
        #expect(document.annotations.isEmpty)
        document.undo()
        #expect(document.annotations.isEmpty)
    }

    @Test func testStepNumbersCountUpFromOne() {
        var document = AnnotationDocument()
        document.addStep(at: .zero)
        document.addStep(at: CGPoint(x: 5, y: 5))
        let numbers = document.annotations.compactMap { annotation -> Int? in
            if case .step(let number, _) = annotation { return number }
            return nil
        }
        #expect(numbers == [1, 2])
    }

    @Test func testStepNumberFollowsUndo() {
        var document = AnnotationDocument()
        document.addStep(at: .zero)
        document.undo()
        document.addStep(at: .zero)
        if case .step(let number, _)? = document.annotations.first {
            #expect(number == 1)
        } else {
            Issue.record("expected a step annotation")
        }
    }
}

struct TextRegionTests {
    @Test func testNormalizedBottomLeftBoxBecomesTopLeftPixels() {
        // Vision: normalized, origin bottom-left. A box at the bottom-left
        // quarter of a 200x100 image.
        let rect = TextRegions.pixelRect(
            normalized: CGRect(x: 0, y: 0, width: 0.5, height: 0.25),
            imageWidth: 200,
            imageHeight: 100
        )
        #expect(rect == CGRect(x: 0, y: 75, width: 100, height: 25))
    }
}

struct ScreenGeometryExtrasTests {
    @Test func testTopLeftGlobalRectMapsToAppKitBottomLeft() {
        // Primary screen 900 points tall. A window 100 points from the top,
        // 50 tall, sits 750 points up from the bottom of the global space.
        let rect = CaptureGeometry.appKitRect(
            fromTopLeftGlobal: CGRect(x: 10, y: 100, width: 300, height: 50),
            primaryScreenHeight: 900
        )
        #expect(rect == CGRect(x: 10, y: 750, width: 300, height: 50))
    }

    @Test func testHexAndRGBFormatting() {
        let color = SampledColor(red: 255, green: 128, blue: 10)
        #expect(color.hex == "#FF800A")
        #expect(color.rgbText == "rgb(255, 128, 10)")
    }

    @Test func testRedactionFindsOnlyLinesWithSensitiveText() {
        let lines = [
            TextLine(text: "Contact jane@example.com", box: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.1)),
            TextLine(text: "Quarterly totals", box: CGRect(x: 0, y: 0.8, width: 0.5, height: 0.1)),
        ]
        let rects = Redaction.sensitiveRects(in: lines, imageWidth: 200, imageHeight: 100)
        #expect(rects.count == 1)
        #expect(rects.first == CGRect(x: 0, y: 40, width: 100, height: 10))
    }
}
