import CoreGraphics
import Testing
@testable import UltraMacCore

private let primaryScreen = CGRect(x: 0, y: 0, width: 1440, height: 900)
private let secondaryScreen = CGRect(x: -1440, y: 0, width: 1440, height: 900)
private let menuBarHeight: CGFloat = 24

@Test func testClickInMenuBarIsExempt() {
    let frames = [primaryScreen, secondaryScreen]
    // Interior of the menu bar band, top edge, and the same band on a
    // secondary display to the left.
    #expect(MenuBarExemption.isExempt(point: CGPoint(x: 100, y: 890), screenFrames: frames, menuBarHeight: menuBarHeight))
    #expect(MenuBarExemption.isExempt(point: CGPoint(x: 100, y: 900), screenFrames: frames, menuBarHeight: menuBarHeight))
    #expect(MenuBarExemption.isExempt(point: CGPoint(x: -100, y: 890), screenFrames: frames, menuBarHeight: menuBarHeight))
}

@Test func testClickBelowMenuBarIsNotExempt() {
    let frames = [primaryScreen, secondaryScreen]
    #expect(!MenuBarExemption.isExempt(point: CGPoint(x: 100, y: 875), screenFrames: frames, menuBarHeight: menuBarHeight))
    #expect(!MenuBarExemption.isExempt(point: CGPoint(x: 100, y: 0), screenFrames: frames, menuBarHeight: menuBarHeight))
    #expect(!MenuBarExemption.isExempt(point: CGPoint(x: 2000, y: 890), screenFrames: frames, menuBarHeight: menuBarHeight))
    #expect(!MenuBarExemption.isExempt(point: CGPoint(x: 100, y: 890), screenFrames: frames, menuBarHeight: 0))
}
