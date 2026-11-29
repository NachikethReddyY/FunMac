import Testing
@testable import FunMacCore

@MainActor
private final class FakeCursorBackend: CursorBackend {
    var hideCount = 0            // how many hides are stacked
    var isCursorVisible: Bool { hideCount == 0 }
    private(set) var totalHides = 0
    func hideCursor() { hideCount += 1; totalHides += 1 }
    func showCursor() { hideCount = max(0, hideCount - 1) }
    func allowControlInBackground() {}
    /// What macOS does on Cmd-Tab: forgets our hide.
    func systemResetsCursor() { hideCount = 0 }
}

@MainActor
struct CursorHiderTests {
    @Test func testHideHidesOnceAndShowRestores() {
        let backend = FakeCursorBackend()
        let hider = SystemCursorHider(backend: backend)
        hider.hide()
        #expect(!backend.isCursorVisible)
        hider.show()
        #expect(backend.isCursorVisible)
    }

    @Test func testEnforceHidesAgainAfterSystemResetsTheCursor() {
        let backend = FakeCursorBackend()
        let hider = SystemCursorHider(backend: backend)
        hider.hide()
        backend.systemResetsCursor()
        #expect(backend.isCursorVisible)
        hider.enforce()
        #expect(!backend.isCursorVisible)
        hider.show()
        #expect(backend.isCursorVisible)
    }

    @Test func testEnforceDoesNotStackHidesWhenAlreadyHidden() {
        let backend = FakeCursorBackend()
        let hider = SystemCursorHider(backend: backend)
        hider.hide()
        for _ in 0..<20 { hider.enforce() }
        #expect(backend.totalHides == 1)
        hider.show()
        #expect(backend.isCursorVisible)
    }

    @Test func testEnforceDoesNothingWhenNotHiding() {
        let backend = FakeCursorBackend()
        let hider = SystemCursorHider(backend: backend)
        hider.enforce()
        #expect(backend.totalHides == 0)
    }

    @Test func testShowAfterManyResetCyclesNeverLeavesCursorHidden() {
        let backend = FakeCursorBackend()
        let hider = SystemCursorHider(backend: backend)
        hider.hide()
        for _ in 0..<5 { backend.systemResetsCursor(); hider.enforce() }
        hider.show()
        #expect(backend.isCursorVisible)
    }
}
