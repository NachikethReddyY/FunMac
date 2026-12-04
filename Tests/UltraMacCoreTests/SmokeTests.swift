import Testing
@testable import UltraMacCore

@Test func testVersionIsSemver() {
    #expect(funMacVersion.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) != nil)
}
