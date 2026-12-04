import CoreGraphics
import Testing
@testable import UltraMacCore

struct ClotheslineLayoutTests {
    @Test func testRopeIsHighestAtTheEdgesAndLowestInTheMiddle() {
        let width: CGFloat = 1000
        let left = ClotheslineLayout.ropeY(x: 0, width: width)
        let middle = ClotheslineLayout.ropeY(x: 500, width: width)
        let right = ClotheslineLayout.ropeY(x: 1000, width: width)
        #expect(left == ClotheslineLayout.ropeTop)
        #expect(right == ClotheslineLayout.ropeTop)
        #expect(middle == ClotheslineLayout.ropeTop + ClotheslineLayout.sag(width: width))
    }

    @Test func testRopeStaysWithinTheLineForOutOfRangeX() {
        #expect(ClotheslineLayout.ropeY(x: -50, width: 1000) == ClotheslineLayout.ropeTop)
        #expect(ClotheslineLayout.ropeY(x: 2000, width: 1000) == ClotheslineLayout.ropeTop)
    }

    @Test func testCardsAreSpacedEvenlyFromTheLeft() {
        let first = ClotheslineLayout.pinX(index: 0)
        let second = ClotheslineLayout.pinX(index: 1)
        #expect(second - first == ClotheslineLayout.cardWidth + ClotheslineLayout.spacing)
    }

    @Test func testCardHangsBelowItsPin() {
        let width: CGFloat = 1200
        let center = ClotheslineLayout.cardCenter(index: 2, width: width)
        let pinY = ClotheslineLayout.ropeY(x: center.x, width: width) + ClotheslineLayout.pinDrop
        #expect(center.y > pinY)
        #expect(center.x == ClotheslineLayout.pinX(index: 2))
    }

    @Test func testCapacityFollowsWidth() {
        #expect(ClotheslineLayout.capacity(forWidth: 1440) == 8)
        #expect(ClotheslineLayout.capacity(forWidth: 60) == 1)
    }
}
