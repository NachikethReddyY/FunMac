import AppKit
import Foundation
import Testing
@testable import UltraMacCore

struct ClotheslineFlightTests {
    private func plist(_ numbers: [Double]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: numbers.map { NSNumber(value: $0) }, format: .binary, options: 0)
    }

    @Test func testCaptureRectIsReadFromTheGlobalTopLeftOrigin() throws {
        // A 900-point-tall primary screen. A 300x200 capture whose top is 100 points down.
        let rect = parseCaptureRect(try plist([50, 100, 300, 200]), primaryScreenHeight: 900)
        #expect(rect == CGRect(x: 50, y: 600, width: 300, height: 200))
    }

    @Test func testMalformedCaptureRectIsIgnored() throws {
        #expect(parseCaptureRect(try plist([1, 2, 3]), primaryScreenHeight: 900) == nil)
        #expect(parseCaptureRect(try plist([0, 0, 1, 1]), primaryScreenHeight: 900) == nil)
        #expect(parseCaptureRect(Data([0, 1, 2]), primaryScreenHeight: 900) == nil)
    }

    @Test func testFileWithoutTheAttributeHasNoCaptureRect() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("plain-\(UUID().uuidString).png")
        try Data([1]).write(to: url)
        #expect(clotheslineCaptureRect(of: url, primaryScreenHeight: 900) == nil)
    }
}
