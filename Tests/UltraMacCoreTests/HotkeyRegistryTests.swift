import Testing
@testable import UltraMacCore

private func combo(_ keyCode: UInt32) -> KeyCombo {
    KeyCombo(keyCode: keyCode, modifiers: 0x1000)
}

@Test func testSecondClaimOfSameComboThrowsConflictNamingFirstOwner() throws {
    let registry = HotkeyRegistry()
    _ = try registry.claim(combo(4), owner: "first")
    do {
        _ = try registry.claim(combo(4), owner: "second")
        Issue.record("expected a conflict for the second claim")
    } catch let error as HotkeyError {
        guard case .conflict(let owner) = error else {
            Issue.record("expected .conflict, got \(error)")
            return
        }
        #expect(owner == "first")
    }
}

@Test func testReleaseFreesComboForReuse() throws {
    let registry = HotkeyRegistry()
    let token = try registry.claim(combo(4), owner: "first")
    registry.release(token)
    let reused = try registry.claim(combo(4), owner: "second")
    #expect(reused != token)
}

@Test func testDifferentCombosCoexist() throws {
    let registry = HotkeyRegistry()
    let first = try registry.claim(combo(4), owner: "first")
    let second = try registry.claim(combo(5), owner: "second")
    #expect(first != second)
}
