import CoreGraphics
import Testing
@testable import UltraMacCore

@Test func testLocalPointSubtractsScreenOrigin() {
    let frame = CGRect(x: -1440, y: 120, width: 1440, height: 900)
    let local = OverlayGeometry.localPoint(global: CGPoint(x: -1000, y: 200), screenFrame: frame)
    #expect(local == CGPoint(x: 440, y: 80))
}

@Test func testScreenIndexPicksFrameContainingPoint() {
    let frames = [
        CGRect(x: 0, y: 0, width: 100, height: 100),
        CGRect(x: 100, y: 0, width: 100, height: 100),
    ]
    #expect(OverlayGeometry.screenIndex(containing: CGPoint(x: 150, y: 50), frames: frames) == 1)
}

@Test func testScreenIndexNilWhenOutsideAll() {
    let frames = [CGRect(x: 0, y: 0, width: 100, height: 100)]
    #expect(OverlayGeometry.screenIndex(containing: CGPoint(x: -1, y: 50), frames: frames) == nil)
}
