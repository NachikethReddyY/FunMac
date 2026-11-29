import Testing
@testable import FunMacCore

@Test func testVersionIsSemver() {
    #expect(funMacVersion.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) != nil)
}
