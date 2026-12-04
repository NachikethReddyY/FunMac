import Testing
@testable import UltraMacCore

@MainActor
private final class FakeCursorBackend: CursorBackend {
    enum Operation: Equatable {
        case control(Bool)
        case hide
        case show
    }

    var acceptsControl = true
    var acceptsHide = true
    var acceptsShow = true
    var acceptsRelease = true
    var reportedVisibility: Bool?
    var otherAppHidesCursor = false
    private(set) var hideCount = 0
    private(set) var ownsCursor = false
    private(set) var operations: [Operation] = []
    var isCursorVisible: Bool { reportedVisibility ?? (hideCount == 0 && !otherAppHidesCursor) }
    private(set) var totalHides = 0

    func setCursorControl(_ enabled: Bool) -> Bool {
        operations.append(.control(enabled))
        guard enabled ? acceptsControl : acceptsRelease else { return false }
        ownsCursor = enabled
        return true
    }

    func hideCursor() -> Bool {
        operations.append(.hide)
        guard ownsCursor, acceptsHide else { return false }
        hideCount += 1
        totalHides += 1
        return true
    }

    func showCursor() -> Bool {
        operations.append(.show)
        guard ownsCursor, acceptsShow else { return false }
        hideCount = max(0, hideCount - 1)
        return true
    }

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
        #expect(backend.operations == [.control(true), .hide, .show, .control(false)])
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

    @Test func testTransitionRefreshBalancesHidesEvenWithStaleVisibility() {
        let backend = FakeCursorBackend()
        let hider = SystemCursorHider(backend: backend)
        hider.hide()
        backend.reportedVisibility = false

        hider.enforce(refresh: true)
        #expect(backend.hideCount == 1)

        backend.systemResetsCursor()
        hider.enforce(refresh: true)
        #expect(backend.hideCount == 1)

        hider.show()
        #expect(backend.hideCount == 0)
        #expect(backend.totalHides == 3)
        #expect(!backend.ownsCursor)
    }

    @Test func testRepeatedHideAndRestoreAreIdempotent() {
        let backend = FakeCursorBackend()
        let hider = SystemCursorHider(backend: backend)
        hider.show()
        hider.hide()
        hider.hide()
        hider.show()
        hider.show()
        #expect(backend.operations == [.control(true), .hide, .show, .control(false)])
    }

    @Test func testUnavailableCursorControlDoesNotHideThePointer() {
        let backend = FakeCursorBackend()
        backend.acceptsControl = false
        let hider = SystemCursorHider(backend: backend)
        hider.hide()
        hider.enforce(refresh: true)
        hider.show()
        #expect(backend.isCursorVisible)
        #expect(backend.operations == [.control(true)])
    }

    @Test func testRejectedHideIsRetriedAndNeedsNoShowUntilItSucceeds() {
        let backend = FakeCursorBackend()
        backend.acceptsHide = false
        let hider = SystemCursorHider(backend: backend)
        hider.hide()
        hider.enforce()
        hider.show()
        #expect(backend.operations == [.control(true), .hide, .hide, .control(false)])

        hider.hide()
        backend.acceptsHide = true
        hider.enforce()
        #expect(backend.hideCount == 1)
        hider.show()
        #expect(backend.isCursorVisible)
    }

    @Test func testRestorationRetriesBeforeReleasingOwnership() {
        let backend = FakeCursorBackend()
        let hider = SystemCursorHider(backend: backend)
        hider.hide()
        backend.acceptsShow = false
        hider.show()
        #expect(backend.ownsCursor)
        #expect(backend.operations.last == .show)

        backend.acceptsShow = true
        backend.acceptsRelease = false
        hider.enforce()
        #expect(backend.isCursorVisible)

        backend.acceptsRelease = true
        hider.enforce()
        #expect(!backend.ownsCursor)
        #expect(backend.operations == [.control(true), .hide, .show, .show, .control(false), .control(false)])
    }

    @Test func testRestoringDoesNotUndoAnotherAppsHide() {
        let backend = FakeCursorBackend()
        backend.otherAppHidesCursor = true
        let hider = SystemCursorHider(backend: backend)
        hider.hide()
        hider.show()

        #expect(!backend.isCursorVisible)
        #expect(backend.operations == [.control(true), .hide, .show, .control(false)])
    }

    @Test func testDeinitRestoresBeforeReleasingOwnership() {
        let backend = FakeCursorBackend()
        var hider: SystemCursorHider? = SystemCursorHider(backend: backend)
        hider?.hide()
        hider = nil
        #expect(backend.isCursorVisible)
        #expect(backend.operations == [.control(true), .hide, .show, .control(false)])
    }
}
