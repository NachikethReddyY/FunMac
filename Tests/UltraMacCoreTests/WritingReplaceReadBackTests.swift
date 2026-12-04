import AppKit
import Testing
@testable import UltraMacCore

struct WritingReplaceReadBackTests {
    private func readBack(_ atSpan: String?, _ atWritten: String?, counts: (Int?, Int?) = (10, 10),
                          flagged: String = "teh", replacement: String = "the") -> AXCalls.ReadBack {
        AXCalls.readBack(atSpan: atSpan, atWritten: atWritten, countBefore: counts.0, countAfter: counts.1,
                         span: TextSpan(location: 0, length: flagged.utf16.count),
                         flagged: flagged, replacement: replacement)
    }

    @Test func tellsReplacedUnchangedAndUnclearApart() {
        #expect(readBack("the", "the") == .replaced)
        #expect(readBack("teh", "teh") == .unchanged)
        #expect(readBack("xyz", "xyz") == .unclear)
        #expect(readBack(nil, nil) == .unclear)
    }

    @Test func aShorterReplacementIsJudgedByTheCount() {
        func shorter(_ after: Int?) -> AXCalls.ReadBack {
            readBack("Thee", "The", counts: (10, after), flagged: "Thee", replacement: "The")
        }
        #expect(shorter(9) == .replaced)
        #expect(shorter(10) == .unchanged)
        #expect(shorter(14) == .unclear)
        #expect(shorter(nil) == .unclear)
    }

    @Test func anAcceptedChangeIsWaitedFor() {
        var looks: [AXCalls.ReadBack] = [.unchanged, .unchanged, .replaced]
        #expect(AXCalls.settle(accepted: true, pause: {}) { looks.removeFirst() } == .replaced)
        var pauses = 0
        #expect(AXCalls.settle(accepted: true, pause: { pauses += 1 }) { .unchanged } == .unchanged)
        #expect(pauses == 10)
        #expect(AXCalls.settle(accepted: false, pause: { pauses += 1 }) { .unchanged } == .unchanged)
        #expect(pauses == 10)
    }
}

@MainActor
struct CopySelectionTests {
    @Test func cancellingAfterTheCopyWasAskedForStillRestoresTheClipboard() async {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("earlier", forType: .string)
        var asked = false
        let read = Task { @MainActor in
            await SystemTextInserter.copySelection(from: pasteboard, press: { asked = true }, stillInFront: { true })
        }
        while !asked { await Task.yield() }
        read.cancel()
        // The app answers a little later.
        await Task.detached { try? await Task.sleep(for: .milliseconds(60)) }.value
        pasteboard.clearContents()
        pasteboard.setString("selected", forType: .string)
        #expect(await read.value == "selected")
        #expect(pasteboard.string(forType: .string) == "earlier")
    }
}
