import CoreGraphics
import Testing
@testable import UltraMacCore

private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
private let panelSize = CGSize(width: 320, height: 360)

@Test func testPanelIsCentredUnderAnchor() {
    let anchor = CGRect(x: 700, y: 876, width: 40, height: 24)
    let origin = PanelPlacement.origin(anchor: anchor, size: panelSize, screen: screen)
    #expect(origin.x == anchor.midX - panelSize.width / 2)
    #expect(origin.y == anchor.minY - 4 - panelSize.height)
}

@Test func testPanelIsClampedToRightEdge() {
    let anchor = CGRect(x: 1400, y: 876, width: 40, height: 24)
    let origin = PanelPlacement.origin(anchor: anchor, size: panelSize, screen: screen)
    #expect(origin.x + panelSize.width <= screen.maxX - PanelPlacement.edgeMargin)
}

@Test func testPanelIsClampedToLeftEdge() {
    let anchor = CGRect(x: 0, y: 876, width: 20, height: 24)
    let origin = PanelPlacement.origin(anchor: anchor, size: panelSize, screen: screen)
    #expect(origin.x == screen.minX + PanelPlacement.edgeMargin)
}
