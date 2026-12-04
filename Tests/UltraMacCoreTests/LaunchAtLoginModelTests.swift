import Foundation
import Testing
@testable import UltraMacCore

@MainActor
final class FakeLaunchAtLogin: LaunchAtLoginControlling {
    var status: LaunchAtLoginStatus
    /// Status that a successful register/unregister leaves behind.
    var statusAfterRegister: LaunchAtLoginStatus = .enabled
    var failure: Error?
    private(set) var calls: [Bool] = []

    init(status: LaunchAtLoginStatus = .notRegistered) {
        self.status = status
    }

    func setEnabled(_ enabled: Bool) throws {
        calls.append(enabled)
        if let failure { throw failure }
        status = enabled ? statusAfterRegister : .notRegistered
    }
}

private struct FakeError: LocalizedError {
    var errorDescription: String? { "boom" }
}

@MainActor
struct LaunchAtLoginModelTests {
    @Test func testDefaultsToOffWhenNotRegistered() {
        let model = LaunchAtLoginModel(controller: FakeLaunchAtLogin(status: .notRegistered))
        #expect(model.isEnabled == false)
        #expect(model.hint == nil)
        #expect(model.errorMessage == nil)
    }

    @Test func testTurningOnRegistersWithController() {
        let fake = FakeLaunchAtLogin()
        let model = LaunchAtLoginModel(controller: fake)

        model.setEnabled(true)

        #expect(fake.calls == [true])
        #expect(model.isEnabled == true)
        #expect(model.errorMessage == nil)
    }

    @Test func testTurningOffUnregistersWithController() {
        let fake = FakeLaunchAtLogin(status: .enabled)
        let model = LaunchAtLoginModel(controller: fake)
        #expect(model.isEnabled == true)

        model.setEnabled(false)

        #expect(fake.calls == [false])
        #expect(model.isEnabled == false)
    }

    @Test func testRequiresApprovalShowsHintAndStaysOn() {
        let fake = FakeLaunchAtLogin()
        fake.statusAfterRegister = .requiresApproval
        let model = LaunchAtLoginModel(controller: fake)

        model.setEnabled(true)

        #expect(model.isEnabled == true)
        #expect(model.hint == "Approve Ultra Mac in System Settings > General > Login Items")
        #expect(model.errorMessage == nil)
    }

    @Test func testNotFoundShowsHintAndStaysOff() {
        let model = LaunchAtLoginModel(controller: FakeLaunchAtLogin(status: .notFound))
        #expect(model.isEnabled == false)
        #expect(model.hint?.isEmpty == false)
    }

    @Test func testErrorSetsMessageAndRevertsToggle() {
        let fake = FakeLaunchAtLogin()
        fake.failure = FakeError()
        let model = LaunchAtLoginModel(controller: fake)

        model.setEnabled(true)

        #expect(fake.calls == [true])
        #expect(model.isEnabled == false)
        #expect(model.errorMessage?.contains("boom") == true)
    }

    @Test func testSuccessfulChangeClearsPreviousError() {
        let fake = FakeLaunchAtLogin()
        fake.failure = FakeError()
        let model = LaunchAtLoginModel(controller: fake)
        model.setEnabled(true)
        #expect(model.errorMessage != nil)

        fake.failure = nil
        model.setEnabled(true)

        #expect(model.errorMessage == nil)
        #expect(model.isEnabled == true)
    }
}
