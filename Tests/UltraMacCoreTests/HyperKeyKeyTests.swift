import Foundation
import Testing
@testable import UltraMacCore

@Test func everyHyperKeyHasUniqueHIDUsage() {
    let usages = HyperKeyKey.allCases.map(\.hidUsage)
    #expect(Set(usages).count == HyperKeyKey.allCases.count)
}

@Test func everyHyperKeyHasUniqueTapKeyCodeAndDisplayName() {
    #expect(Set(HyperKeyKey.allCases.map(\.tapKeyCode)).count == HyperKeyKey.allCases.count)
    #expect(Set(HyperKeyKey.allCases.map(\.displayName)).count == HyperKeyKey.allCases.count)
    #expect(HyperKeyKey.allCases.allSatisfy { !$0.displayName.isEmpty && !$0.caveat.isEmpty })
}

@Test func catalogMatchesDecisionD1Usages() {
    #expect(HyperKeyKey.capsLock.hidUsage == 0x700000039)
    #expect(HyperKeyKey.leftControl.hidUsage == 0x7000000E0)
    #expect(HyperKeyKey.rightCommand.hidUsage == 0x7000000E7)
    #expect(HyperKeyKey.allCases.count == 9)
}

@Test func capsLockIsTheOnlyNonModifierChoice() {
    let nonModifiers = HyperKeyKey.allCases.filter { !$0.isModifier }
    #expect(nonModifiers == [.capsLock])
}

@Test func trigger_isF19() {
    #expect(HyperKeyTrigger.hidUsage == 0x70000006E)
    #expect(HyperKeyTrigger.keyCode == 80)
}
