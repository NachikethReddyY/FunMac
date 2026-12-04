import Testing
@testable import UltraMacCore

struct HyperKeyStatusTests {
    @Test func testNoKeyChosenIsOff() {
        #expect(HyperKeyStatus.from(keyChosen: false, featureEnabled: true, isActive: false,
                                    needsAccessibility: false, needsInputMonitoring: false) == .off)
    }

    @Test func testFeatureDisabledIsOffEvenWithAKey() {
        #expect(HyperKeyStatus.from(keyChosen: true, featureEnabled: false, isActive: false,
                                    needsAccessibility: false, needsInputMonitoring: false) == .off)
    }

    @Test func testRunningWithoutMissingPermissionsIsActive() {
        #expect(HyperKeyStatus.from(keyChosen: true, featureEnabled: true, isActive: true,
                                    needsAccessibility: false, needsInputMonitoring: false) == .active)
    }

    @Test func testMissingInputMonitoringNeedsPermission() {
        #expect(HyperKeyStatus.from(keyChosen: true, featureEnabled: true, isActive: false,
                                    needsAccessibility: false, needsInputMonitoring: true) == .needsPermission)
    }

    @Test func testMissingAccessibilityNeedsPermission() {
        #expect(HyperKeyStatus.from(keyChosen: true, featureEnabled: true, isActive: false,
                                    needsAccessibility: true, needsInputMonitoring: false) == .needsPermission)
    }
}
