import ApplicationServices
import Testing
@testable import UltraMacCore

@Suite struct ScreenSpaceTests {
    @Test func flipsARectOnThePrimaryScreen() {
        let rect = ScreenSpace.appKitRect(
            fromAX: CGRect(x: 100, y: 200, width: 50, height: 20), primaryScreenHeight: 1080)
        #expect(rect == CGRect(x: 100, y: 860, width: 50, height: 20))
    }

    @Test func flipsARectOnAScreenAboveThePrimary() {
        let rect = ScreenSpace.appKitRect(
            fromAX: CGRect(x: -300, y: -500, width: 40, height: 16), primaryScreenHeight: 1080)
        #expect(rect == CGRect(x: -300, y: 1564, width: 40, height: 16))
    }

    @Test func acceptsAnOrdinaryWordBox() {
        let window = CGRect(x: 0, y: 0, width: 800, height: 600)
        #expect(ScreenSpace.isPlausibleWordBox(CGRect(x: 20, y: 20, width: 40, height: 16), window: window))
        #expect(ScreenSpace.isPlausibleWordBox(CGRect(x: 20, y: 20, width: 40, height: 16), window: nil))
        #expect(ScreenSpace.isPlausibleWordBox(CGRect(x: 0, y: 0, width: 1600, height: 120), window: nil))
    }

    @Test(arguments: [
        CGRect.zero,
        CGRect(x: 10, y: 10, width: 0, height: 16),
        CGRect(x: 10, y: 10, width: 40, height: 0.5),
        CGRect(x: 10, y: 10, width: -40, height: 16),
        CGRect(x: 10, y: 10, width: 40, height: 121),
        CGRect(x: 10, y: 10, width: 1601, height: 16),
        CGRect.null,
        CGRect.infinite,
    ])
    func rejectsEmptyAndHugeBoxes(_ rect: CGRect) {
        #expect(!ScreenSpace.isPlausibleWordBox(rect, window: nil))
    }

    @Test func requiresTheCentreNearTheWindow() {
        let window = CGRect(x: 100, y: 100, width: 400, height: 300)
        // Centre 6 pt left of the window: within the margin.
        #expect(ScreenSpace.isPlausibleWordBox(CGRect(x: 74, y: 200, width: 40, height: 16), window: window))
        // Centre 20 pt left of the window.
        #expect(!ScreenSpace.isPlausibleWordBox(CGRect(x: 60, y: 200, width: 40, height: 16), window: window))
        #expect(!ScreenSpace.isPlausibleWordBox(CGRect(x: 200, y: 900, width: 40, height: 16), window: window))
    }

    @Test(arguments: ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"])
    func textRolesTakeText(_ role: String) {
        #expect(FieldClassifier.kind(role: role, subrole: nil, valueSettable: nil, hasSelectedRange: false) == .text)
    }

    @Test(arguments: [
        "AXButton", "AXLink", "AXImage", "AXStaticText", "AXList", "AXOutline", "AXTable", "AXRow", "AXCell",
        "AXWebArea", "AXMenuItem", "AXCheckBox", "AXRadioButton", "AXSlider", "AXTabGroup",
    ])
    func otherRolesDoNotTakeText(_ role: String) {
        #expect(FieldClassifier.kind(role: role, subrole: nil, valueSettable: true, hasSelectedRange: true) == .notText)
    }

    @Test func unknownRolesNeedASettableValueAndASelection() {
        func kind(_ role: String?, _ settable: Bool?, _ range: Bool) -> FieldKind {
            FieldClassifier.kind(role: role, subrole: nil, valueSettable: settable, hasSelectedRange: range)
        }
        #expect(kind("AXGroup", true, true) == .text)
        #expect(kind(nil, true, true) == .text)
        #expect(kind("AXGroup", true, false) == .unknown)
        #expect(kind("AXGroup", false, true) == .unknown)
        #expect(kind("AXGroup", nil, true) == .unknown)
    }

    @Test func secureSubroleOrSecureInputIsSecure() {
        #expect(FieldClassifier.isSecure(subrole: kAXSecureTextFieldSubrole, secureInput: false))
        #expect(FieldClassifier.isSecure(subrole: nil, secureInput: true))
        #expect(!FieldClassifier.isSecure(subrole: nil, secureInput: false))
        #expect(!FieldClassifier.isSecure(subrole: "AXSearchField", secureInput: false))
    }
}
