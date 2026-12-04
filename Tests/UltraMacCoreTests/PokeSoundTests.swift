import AVFoundation
import Foundation
import Testing
@testable import UltraMacCore

@Test func testMutedPokeSettingsDoNotPlay() {
    #expect(!PokeSound.shouldPlay(settings: PokeSettings(volume: 0)))
    #expect(!PokeSound.shouldPlay(settings: PokeSettings(volume: -0.3)))
    #expect(!PokeSound.shouldPlay(settings: PokeSettings(volume: .nan)))
    #expect(!PokeSound.shouldPlay(settings: PokeSettings(soundEnabled: false)))
    #expect(PokeSound.shouldPlay(settings: PokeSettings(volume: 0.01)))
}

@Test(arguments: [
    (PokeSoundChoice.pop, "Pop"), (.tink, "Tink"), (.bottle, "Bottle"),
    (.morse, "Morse"), (.funk, "Funk"),
])
func testBuiltInSoundMapping(choice: PokeSoundChoice, name: String) {
    #expect(choice.systemSoundURL?.path == "/System/Library/Sounds/\(name).aiff")
}

@Test func testNonSystemSoundsHaveNoSystemFile() {
    #expect(PokeSoundChoice.knock.systemSoundURL == nil)
    #expect(PokeSoundChoice.custom.systemSoundURL == nil)
}

@Test func testKnockWAVIsShortAndBounded() throws {
    let data = PokeSound.knockWAV
    #expect(String(decoding: data.prefix(4), as: UTF8.self) == "RIFF")
    #expect(data.count == 44 + 2 * 4_320)
    let samples = stride(from: 44, to: data.count, by: 2).map { offset in
        Int(Int16(bitPattern: UInt16(data[offset]) | UInt16(data[offset + 1]) << 8))
    }
    let peak = try #require(samples.map { abs($0) }.max())
    #expect(peak > 2_000)
    #expect(peak <= Int(Double(Int16.max) * 0.85))
    #expect(samples.first == 0)
    #expect(samples.last == 0)
    let player = try AVAudioPlayer(data: data)
    #expect(abs(player.duration - 0.09) < 0.001)
}

@Test func testMissingOrUndecodableCustomSoundFallsBackToPop() throws {
    let directory = try makeSoundTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let pop = try #require(PokeSoundChoice.pop.systemSoundURL)
    let file = directory.appendingPathComponent("custom.wav")
    let settings = PokeSettings(soundChoice: .custom, customSoundFile: file.lastPathComponent)

    #expect(PokeSound.source(for: settings, in: directory) == .file(pop))
    try Data("corrupt WAV".utf8).write(to: file)
    let pool = PokeSound.makePool(for: PokeSound.source(for: settings, in: directory), capacity: 1)
    let fallback = try #require(pool.players.first)
    #expect(fallback.duration == (try AVAudioPlayer(contentsOf: pop)).duration)
    try PokeSound.knockWAV.write(to: file)
    #expect(PokeSound.source(for: settings, in: directory) == .file(file))
    #expect(PokeSound.source(
        for: PokeSettings(soundChoice: .custom, customSoundFile: "../custom.wav"), in: directory
    ) == .file(pop))
}

@Test func testRejectsOversizedOrOverlongAudio() throws {
    let directory = try makeSoundTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let oversized = directory.appendingPathComponent("oversized.wav")
    try Data(count: 10_000_001).write(to: oversized)
    #expect(throws: PokeSoundImportError.fileTooLarge) {
        try PokeSound.importFile(oversized, into: directory.appendingPathComponent("Sounds"))
    }

    let overlong = directory.appendingPathComponent("overlong.wav")
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 8_000, channels: 1))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 88_000))
    buffer.frameLength = buffer.frameCapacity
    let audio = try AVAudioFile(forWriting: overlong, settings: format.settings)
    try audio.write(from: buffer)
    audio.close()
    #expect(throws: PokeSoundImportError.soundTooLong) {
        try PokeSound.importFile(overlong, into: directory.appendingPathComponent("Sounds"))
    }
    #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("Sounds").path))
}

@Test func testImportCreatesDirectoryAndCopiesFilesWithoutOverwriting() throws {
    let directory = try makeSoundTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = directory.appendingPathComponent("tap.wav")
    try PokeSound.knockWAV.write(to: source)
    let sounds = directory.appendingPathComponent("Sounds")

    let first = try PokeSound.importFile(source, into: sounds)
    let second = try PokeSound.importFile(source, into: sounds)
    #expect(first == "tap.wav")
    #expect(first != second)
    #expect(try Data(contentsOf: sounds.appendingPathComponent(first)) == PokeSound.knockWAV)
    #expect(try Data(contentsOf: sounds.appendingPathComponent(second)) == PokeSound.knockWAV)
}

@Test func testPoolCapsPlayersAndLeavesBusyPlayersAlone() {
    let capacity = PokeSound.playerCapacity
    var created = 0
    var busy: Set<Int> = []
    let pool = PokeSoundPool(capacity: capacity) {
        created += 1
        return created
    }

    for _ in 0..<50 {
        if let player = pool.available(where: { !busy.contains($0) }) {
            busy.insert(player)
        }
    }
    #expect(created == capacity)
    #expect(busy.count == capacity)
    #expect(pool.available(where: { !busy.contains($0) }) == nil)

    busy.remove(3)
    #expect(pool.available(where: { !busy.contains($0) }) == 3)
}

@Test func testAudioPlayersPrepareAndStart() throws {
    let url = try #require(PokeSoundChoice.pop.systemSoundURL)
    let pool = PokeSound.makePool(for: .file(url), capacity: PokeSound.playerCapacity)
    #expect(pool.players.count == PokeSound.playerCapacity)
    let player = try #require(pool.players.first)
    player.volume = 0.01
    #expect(player.play())
    player.stop()
}

private func makeSoundTestDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}
