import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import UltraMacCore

/// End to end: a real FSEvents watch, a real file dropped in, the real pipeline, and the ledger.
@MainActor
@Suite struct OptimiserServiceTests {
    @Test func watchedFolderOptimisesADroppedImage() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ultramac-service-\(UUID().uuidString)")
        let folder = root.appendingPathComponent("Watched")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suite = "ultramac.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = OptimiserSettings(defaults: defaults)
        settings.upsert(FolderRule(
            folderPath: folder.path,
            automations: [Automation(name: "Screenshots to PNG", steps: [.convert(.png)])]
        ))
        let service = OptimiserService(
            settings: settings,
            ledger: LedgerStore(fileURL: root.appendingPathComponent("ledger.json")),
            router: EngineRouter(engines: [AppleImageEngine()])
        )
        service.start()
        defer { service.stop() }

        // Let the stream start before the file appears; FSEvents only reports changes after it starts.
        try await Task.sleep(for: .seconds(1))
        // Written by another process, as a browser or screenshot tool would. FSEvents has IgnoreSelf set,
        // so writes from this test process would be deliberately ignored.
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
