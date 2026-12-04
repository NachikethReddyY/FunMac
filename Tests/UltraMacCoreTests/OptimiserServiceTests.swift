import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import UltraMacCore

/// End to end: a real FSEvents watch, a real file dropped in, the real pipeline, and the ledger.
@MainActor
@Suite(.serialized) struct OptimiserServiceTests {
    /// A temp folder, throwaway defaults and a temp ledger: nothing of the user's is touched.
    private struct Sandbox {
        let root: URL
        let folder: URL
        let suite: String
        let defaults: UserDefaults

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("ultramac-service-\(UUID().uuidString)")
            folder = root.appendingPathComponent("Watched")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            suite = "ultramac.test.\(UUID().uuidString)"
            defaults = try #require(UserDefaults(suiteName: suite))
        }

        @MainActor func service(_ settings: OptimiserSettings) -> OptimiserService {
            OptimiserService(
                settings: settings,
                ledger: LedgerStore(fileURL: root.appendingPathComponent("ledger.json")),
                router: EngineRouter(engines: [AppleImageEngine()]),
                overflowDelay: .milliseconds(100),
                constraint: { nil }
            )
        }

        func remove() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
    }

    private func rule(_ folder: URL, maxFilesPerBurst: Int = 25) -> FolderRule {
        FolderRule(
            folderPath: folder.path,
            maxFilesPerBurst: maxFilesPerBurst,
            automations: [Automation(name: "Screenshots to PNG", filter: FilterCondition(kinds: [.jpeg]), steps: [.convert(.png)])]
        )
    }

    private func wait(seconds: Double = 15, until condition: () -> Bool) async throws -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            try await Task.sleep(for: .milliseconds(100))
        }
        return condition()
    }

    @Test func watchedFolderOptimisesADroppedImage() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let root = box.root, folder = box.folder
        let settings = OptimiserSettings(defaults: box.defaults)
        settings.upsert(rule(folder))
        let service = box.service(settings)
        service.start()
        defer { service.stop() }

        // Let the stream start before the file appears; FSEvents only reports changes after it starts.
        try await Task.sleep(for: .seconds(1))
        // Written by another process, as a browser or screenshot tool would.
        let staging = root.appendingPathComponent("staged.jpg")
        try writeJPEG(to: staging)
        try copyFromAnotherProcess(staging, to: folder.appendingPathComponent("Screenshot.jpg"))

        var handled: SavingsRecord?
        for _ in 0..<60 {
            if let record = service.recent.first { handled = record; break }
            try await Task.sleep(for: .milliseconds(250))
        }

        let record = try #require(handled, "no record appeared within 15 seconds")
        #expect(record.fileName == "Screenshot.jpg")
        #expect(record.outcome == .replaced)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Screenshot.png").path))
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("Screenshot.jpg").path))
    }

    /// Ultra Mac's own screenshots are written by this process, so they must be reported too.
    @Test func watcherReportsFilesThisProcessWrites() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let seen = Seen()
        let watcher = FolderWatcher(folder: box.folder.path) { seen.add($0.files) }
        watcher.start()
        defer { watcher.stop() }
        try await Task.sleep(for: .seconds(1))
        try Data("x".utf8).write(to: box.folder.appendingPathComponent("own.png"))

        #expect(try await wait(seconds: 5) { seen.names.contains("own.png") })
    }

    @Test func filesBeyondTheFloodGuardAreAllProcessed() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let settings = OptimiserSettings(defaults: box.defaults)
        settings.upsert(rule(box.folder, maxFilesPerBurst: 2))
        let service = box.service(settings)
        service.start()
        defer { service.stop() }
        try await Task.sleep(for: .seconds(1))
        for index in 1...6 { try writeJPEG(to: box.folder.appendingPathComponent("\(index).jpg")) }

        #expect(try await wait(seconds: 30) { service.recent.count == 6 })
        #expect(try await wait { service.notice == nil })
        // Seeing its own results again neither processes them nor counts them as left alone.
        try await Task.sleep(for: .seconds(2))
        #expect(service.recent.count == 6)
        #expect(service.skipCounts[.alreadyOptimised] == nil)
    }

    @Test func catchesUpOnFilesThatArrivedWhileStopped() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        let settings = OptimiserSettings(defaults: box.defaults)
        settings.upsert(rule(box.folder))
        let service = box.service(settings)
        service.start()
        try await Task.sleep(for: .seconds(1))
        service.stop()
        try writeJPEG(to: box.folder.appendingPathComponent("missed.jpg"))
        try await Task.sleep(for: .seconds(1))
        #expect(service.recent.isEmpty)

        service.start()
        defer { service.stop() }
        #expect(try await wait { service.recent.first?.fileName == "missed.jpg" })
    }

    @Test func processExistingHandlesFilesAndCountsSkips() async throws {
        let box = try Sandbox()
        defer { box.remove() }
        try writeJPEG(to: box.folder.appendingPathComponent("old.jpg"))
        try Data("notes".utf8).write(to: box.folder.appendingPathComponent("notes.txt"))
        try writeJPEG(to: box.folder.appendingPathComponent(".hidden.jpg"))
        let settings = OptimiserSettings(defaults: box.defaults)
        let folderRule = rule(box.folder)
        settings.upsert(folderRule)
        let service = box.service(settings)
        service.processExisting(ruleID: folderRule.id)

        #expect(try await wait { service.recent.count == 1 && service.skipCounts[.notAnImage] == 1 })
        #expect(service.skipCounts[.hidden] == nil)
        #expect(OptimiserSettings(defaults: box.defaults).skipCounts[.notAnImage] == 1)
        service.clearHistory()
        #expect(service.skipCounts.isEmpty)
        #expect(OptimiserSettings(defaults: box.defaults).skipCounts.isEmpty)
    }

    @Test func catchUpReachesBackAWeekButNotBeforeTheFolderWasAdded() {
        let now = Date()
        let day: TimeInterval = 24 * 60 * 60
        let old = FolderRule(folderPath: "/tmp/x", createdAt: nil)
        let recent = FolderRule(folderPath: "/tmp/x", createdAt: now.addingTimeInterval(-day))
        #expect(OptimiserService.catchUpCutoff(for: old, now: now) == now.addingTimeInterval(-7 * day))
        #expect(OptimiserService.catchUpCutoff(for: recent, now: now) == now.addingTimeInterval(-day))
    }

    @Test func rulesSavedWithoutACreationDateStillLoad() throws {
        let data = try JSONEncoder().encode(FolderRule(folderPath: "/tmp/x", createdAt: nil))
        #expect(!String(decoding: data, as: UTF8.self).contains("createdAt"))
        #expect(try JSONDecoder().decode(FolderRule.self, from: data).createdAt == nil)
    }

    @Test func resumesOnlyFromAUsableEventID() {
        #expect(FolderWatcher.resumeID(stored: 10, current: 20) == 10)
        #expect(FolderWatcher.resumeID(stored: 30, current: 20) == nil)
        #expect(FolderWatcher.resumeID(stored: nil, current: 20) == nil)
    }

    @Test func statusSaysWhatIsHappening() {
        func line(paused: Bool = false, constraint: PowerConstraint? = nil, files: Int = 0, backlog: Bool = false, folders: Int = 2) -> String {
            OptimiserService.statusLine(isPaused: paused, constraint: constraint, files: files, allBacklog: backlog, folders: folders)
        }
        #expect(line() == "Watching 2 folders")
        #expect(line(files: 3) == "Working on 3 files…")
        #expect(line(paused: true, files: 3) == "Paused")
        #expect(line(constraint: .lowPowerMode, files: 3, backlog: true) == "Paused while Low Power Mode is on")
        #expect(line(constraint: .lowPowerMode, files: 3) == "Working on 3 files…")
    }

    private func copyFromAnotherProcess(_ source: URL, to destination: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/cp")
        process.arguments = [source.path, destination.path]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    private func writeJPEG(to url: URL) throws {
        let space = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0.2, green: 0.6, blue: 0.9, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }
}

private final class Seen: @unchecked Sendable {
    private let lock = NSLock()
    private var paths: [String] = []
    var names: [String] { lock.withLock { paths.map { ($0 as NSString).lastPathComponent } } }
    func add(_ new: [String]) { lock.withLock { paths += new } }
}
