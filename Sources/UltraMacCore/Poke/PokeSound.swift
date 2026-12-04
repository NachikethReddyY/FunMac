import AVFoundation
import Foundation

public enum PokeSoundChoice: String, Codable, CaseIterable, Sendable {
    case pop, tink, bottle, morse, funk, knock, custom

    var title: String { rawValue.capitalized }

    fileprivate static let systemDirectory = URL(fileURLWithPath: "/System/Library/Sounds", isDirectory: true)
    static let defaultSoundURL = systemDirectory.appendingPathComponent("Pop.aiff")

    var systemSoundURL: URL? {
        switch self {
        case .pop: Self.defaultSoundURL
        case .tink, .bottle, .morse, .funk: Self.systemDirectory.appendingPathComponent("\(title).aiff")
        case .knock, .custom: nil
        }
    }
}

enum PokeSoundImportError: LocalizedError {
    case unsupportedFormat, fileTooLarge, soundTooLong, unreadable, storage

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat: "Choose an AIFF, WAV, MP3, or M4A file."
        case .fileTooLarge: "Choose a sound no larger than 10 MB."
        case .soundTooLong: "Choose a sound no longer than 10 seconds."
        case .unreadable: "This audio file could not be read."
        case .storage: "The sound could not be saved."
        }
    }
}

public enum PokeSound {
    static let playerCapacity = 12
    private static let playback = Playback()
    private static let maxFileSize = 10_000_000
    private static let maxDuration: TimeInterval = 10
    private static let extensions: Set<String> = ["aiff", "aif", "wav", "mp3", "m4a"]

    private static var soundsDirectory: URL {
        URL.applicationSupportDirectory.appendingPathComponent("FunMac/Sounds", isDirectory: true)
    }

    static func shouldPlay(settings: PokeSettings) -> Bool {
        settings.soundEnabled && PokeSettingsRules.volume(settings.volume) > 0
    }

    public static func play(settings: PokeSettings) {
        guard shouldPlay(settings: settings) else { return }
        playback.play(settings: settings)
    }

    static func preload(settings: PokeSettings) {
        guard shouldPlay(settings: settings) else { return }
        playback.preload(settings: settings)
    }

    enum Source: Equatable {
        case file(URL)
        case knock

        func makePlayer() throws -> AVAudioPlayer {
            switch self {
            case .file(let url): try AVAudioPlayer(contentsOf: url)
            case .knock: try AVAudioPlayer(data: PokeSound.knockWAV)
            }
        }
    }

    static func source(for settings: PokeSettings, in directory: URL) -> Source {
        switch settings.soundChoice {
        case .knock:
            return .knock
        case .custom:
            if let filename = settings.customSoundFile,
               !filename.contains("/"), extensions.contains((filename as NSString).pathExtension.lowercased()) {
                let file = directory.appendingPathComponent(filename, isDirectory: false)
                if (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                    return .file(file)
                }
            }
            return .file(PokeSoundChoice.defaultSoundURL)
        default:
            return .file(settings.soundChoice.systemSoundURL ?? PokeSoundChoice.defaultSoundURL)
        }
    }

    static func makePool(for source: Source, capacity: Int) -> PokeSoundPool<AVAudioPlayer> {
        let pool = PokeSoundPool<AVAudioPlayer>(capacity: capacity) {
            guard let player = try? source.makePlayer(), player.prepareToPlay() else { return nil }
            return player
        }
        let fallback = Source.file(PokeSoundChoice.defaultSoundURL)
        if pool.players.isEmpty, source != fallback {
            return makePool(for: fallback, capacity: capacity)
        }
        return pool
    }

    static func importFile(_ url: URL) throws -> String {
        try importFile(url, into: soundsDirectory)
    }

    static func importFile(_ url: URL, into directory: URL) throws -> String {
        guard extensions.contains(url.pathExtension.lowercased()) else {
            throw PokeSoundImportError.unsupportedFormat
        }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize else {
            throw PokeSoundImportError.unreadable
        }
        guard size <= maxFileSize else { throw PokeSoundImportError.fileTooLarge }
        guard let data = try? Data(contentsOf: url) else { throw PokeSoundImportError.unreadable }
        guard data.count <= maxFileSize else { throw PokeSoundImportError.fileTooLarge }
        guard let player = try? AVAudioPlayer(data: data), player.duration.isFinite, player.duration > 0 else {
            throw PokeSoundImportError.unreadable
        }
        guard player.duration <= maxDuration else { throw PokeSoundImportError.soundTooLong }

        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let destination = directory.appendingPathComponent(url.lastPathComponent, isDirectory: false)
            do {
                try data.write(to: destination, options: .withoutOverwriting)
                return destination.lastPathComponent
            } catch CocoaError.fileWriteFileExists {
                let filename = "\(UUID().uuidString).\(url.pathExtension)"
                try data.write(to: directory.appendingPathComponent(filename), options: .withoutOverwriting)
                return filename
            }
        } catch {
            throw PokeSoundImportError.storage
        }
    }

    static let knockWAV: Data = {
        let sampleRate = 48_000
        let frameCount = 4_320
        let sampleBytes = UInt32(frameCount * MemoryLayout<Int16>.size)
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: "RIFF".utf8)
        append(UInt32(36 + sampleBytes))
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1)) // PCM
        append(UInt16(1)) // Mono
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * 2))
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(sampleBytes)

        for index in 0..<frameCount {
            let time = Double(index) / Double(sampleRate)
            let attack = min(time / 0.002, 1)
            let release = min(Double(frameCount - 1 - index) / 480, 1)
            let low = 0.65 * sin(2 * .pi * 185 * time) * exp(-65 * time)
            let high = 0.2 * sin(2 * .pi * 710 * time) * exp(-115 * time)
            append(Int16(Double(Int16.max) * (low + high) * attack * release))
        }
        return data
    }()

    private final class Playback: @unchecked Sendable {
        private let queue = DispatchQueue(label: "funmac.poke.sound", qos: .userInteractive)
        private let pendingTap = DispatchSemaphore(value: 1)
        // AVAudioPlayer instances and both cache fields stay on the audio queue.
        private var loadedSource: Source?
        private var pool: PokeSoundPool<AVAudioPlayer>?

        func preload(settings: PokeSettings) {
            queue.async { self.loadIfNeeded(settings: settings) }
        }

        func play(settings: PokeSettings) {
            // Drop clicks while one is queued or being handled to keep playback timely.
            guard pendingTap.wait(timeout: .now()) == .success else { return }
            queue.async {
                defer { self.pendingTap.signal() }
                self.loadIfNeeded(settings: settings)
                guard let player = self.nextPlayer() else { return }
                player.currentTime = 0
                player.volume = Float(PokeSettingsRules.volume(settings.volume))
                player.play()
            }
        }

        private func nextPlayer() -> AVAudioPlayer? {
            if let idle = pool?.available(where: { !$0.isPlaying }) {
                return idle
            }
            // The built-ins have quiet tails beyond 450 ms. Reuse those
            // voices first during a burst and leave custom clips alone.
            let quiet = pool?.available { player in
                player.currentTime >= 0.45 &&
                    player.url?.deletingLastPathComponent().path == PokeSoundChoice.systemDirectory.path
            }
            quiet?.stop()
            return quiet
        }

        private func loadIfNeeded(settings: PokeSettings) {
            let source = PokeSound.source(for: settings, in: PokeSound.soundsDirectory)
            guard loadedSource != source || pool?.players.isEmpty == true else { return }
            // Release the existing voices before allocating a new set.
            pool = nil
            pool = PokeSound.makePool(for: source, capacity: PokeSound.playerCapacity)
            loadedSource = source
        }
    }
}

struct PokeSoundPool<Player> {
    let players: [Player]

    init(capacity: Int, makePlayer: () -> Player?) {
        var players: [Player] = []
        for _ in 0..<capacity {
            guard let player = makePlayer() else { break }
            players.append(player)
        }
        self.players = players
    }

    func available(where isAvailable: (Player) -> Bool) -> Player? {
        players.first(where: isAvailable)
    }
}
