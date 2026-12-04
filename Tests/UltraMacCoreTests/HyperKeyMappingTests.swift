import Foundation
import Testing
@testable import UltraMacCore

private typealias Entry = HyperKeyMapping.Entry

private let f19 = HyperKeyTrigger.hidUsage

@Test func mergeAddsTriggerForChosenKey() {
    let merged = HyperKeyMapping.mergedEntries(hyperKey: .capsLock, existing: [])
    #expect(merged == [Entry(src: HyperKeyKey.capsLock.hidUsage, dst: f19)])
}

@Test func mergeKeepsUnrelatedRemaps() {
    let escape = Entry(src: 0x700000039 + 0x1, dst: 0x700000029) // any unrelated remap
    let merged = HyperKeyMapping.mergedEntries(hyperKey: .rightCommand, existing: [escape])
    #expect(merged.contains(escape))
    #expect(merged.contains(Entry(src: HyperKeyKey.rightCommand.hidUsage, dst: f19)))
    #expect(merged.count == 2)
}

@Test func mergeReplacesExistingEntryForSameSource() {
    let oldRemap = Entry(src: HyperKeyKey.capsLock.hidUsage, dst: 0x700000029)
    let merged = HyperKeyMapping.mergedEntries(hyperKey: .capsLock, existing: [oldRemap])
    #expect(merged == [Entry(src: HyperKeyKey.capsLock.hidUsage, dst: f19)])
}

@Test func mergeIsIdempotent() {
    let base = [Entry(src: 0x7000000E3, dst: 0x7000000E2)]
    let once = HyperKeyMapping.mergedEntries(hyperKey: .capsLock, existing: base)
    let twice = HyperKeyMapping.mergedEntries(hyperKey: .capsLock, existing: once)
    #expect(once == twice)
}

@Test func noneAddsNothingAndKeepsExisting() {
    #expect(HyperKeyMapping.mergedEntries(hyperKey: nil, existing: []).isEmpty)
    let existing = [Entry(src: 1, dst: 2)]
    #expect(HyperKeyMapping.mergedEntries(hyperKey: nil, existing: existing) == existing)
}

@Test func hidutilJSONHasUserKeyMappingShape() throws {
    let json = HyperKeyMapping.hidutilJSON(hyperKey: .capsLock, existing: [])
    let object = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    let entries = try #require(object?["UserKeyMapping"] as? [[String: Int]])
    #expect(entries == [[
        "HIDKeyboardModifierMappingSrc": HyperKeyKey.capsLock.hidUsage,
        "HIDKeyboardModifierMappingDst": f19,
    ]])
}

@Test func restoreJSONWritesOriginalBack() throws {
    let original = [Entry(src: 7, dst: 8), Entry(src: 9, dst: 10)]
    let json = HyperKeyMapping.restoreJSON(original: original)
    let object = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    let entries = try #require(object?["UserKeyMapping"] as? [[String: Int]])
    #expect(entries.count == 2)
    #expect(entries[0]["HIDKeyboardModifierMappingSrc"] == 7)
    #expect(entries[1]["HIDKeyboardModifierMappingDst"] == 10)
}

@Test func restoreOfEmptyMappingIsEmptyArray() throws {
    let json = HyperKeyMapping.restoreJSON(original: [])
    let object = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    #expect((object?["UserKeyMapping"] as? [Any])?.isEmpty == true)
}

@Test func parsesHidutilOldStylePlist() {
    let output = """
    (
        {
        HIDKeyboardModifierMappingDst = 30064771182;
        HIDKeyboardModifierMappingSrc = 30064771129;
    }
    )
    """
    let entries = HyperKeyMapping.parseGetOutput(output)
    #expect(entries == [Entry(src: 30064771129, dst: 30064771182)])
}

@Test func parsesJSONOutputToo() {
    let output = #"{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":7,"HIDKeyboardModifierMappingDst":8}]}"#
    #expect(HyperKeyMapping.parseGetOutput(output) == [Entry(src: 7, dst: 8)])
}

@Test func emptyOrNullOutputMeansNoMapping() {
    #expect(HyperKeyMapping.parseGetOutput("(null)\n") == [])
    #expect(HyperKeyMapping.parseGetOutput("") == [])
}

@Test func unreadableOutputIsNilSoCallerRefuses() {
    #expect(HyperKeyMapping.parseGetOutput("not a mapping at all {") == nil)
}

@Test func roundTripThroughRestoreJSONAndParse() throws {
    let original = [Entry(src: 30064771129, dst: 30064771130)]
    let json = HyperKeyMapping.restoreJSON(original: original)
    #expect(HyperKeyMapping.parseGetOutput(json) == original)
}

@Test func parsesPerServiceTableWhenEveryRowIsEmpty() {
    let output = """
    RegistryID  Key             Value
    100000953   UserKeyMapping  (null)
    10000081b   UserKeyMapping  (null)
    """
    #expect(HyperKeyMapping.parseGetOutput(output) == [])
}

@Test func mergesNonEmptyRowsFromPerServiceTable() {
    let output = """
    RegistryID  Key             Value
    100000953   UserKeyMapping  (null)
    10000081b   UserKeyMapping  (
        {
        HIDKeyboardModifierMappingDst = 30064771182;
        HIDKeyboardModifierMappingSrc = 30064771129;
    }
    )
    10000082d   UserKeyMapping  (null)
    """
    let expected = [Entry(src: 30064771129, dst: 30064771182)]
    #expect(HyperKeyMapping.parseGetOutput(output) == expected)
}

@Test func tableWithUnreadableNonEmptyRowIsRefused() {
    let output = """
    RegistryID  Key             Value
    100000953   UserKeyMapping  (garbage {
    """
    #expect(HyperKeyMapping.parseGetOutput(output) == nil)
}
