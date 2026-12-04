import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import UltraMacCore

/// Runs the real pipeline on real files in a temporary folder.
@Suite struct ImagePipelineTests {
    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ultramac-pipeline-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Noisy pixels compress badly, so a JPEG re-encode at a lower quality is clearly smaller.
    private func writeImage(to url: URL, type: UTType, noisy: Bool) throws {
        let size = 400
        let space = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for x in stride(from: 0, to: size, by: 4) {
            for y in stride(from: 0, to: size, by: 4) {
                let shade = noisy ? CGFloat.random(in: 0...1) : CGFloat(x) / CGFloat(size)
                context.setFillColor(red: shade, green: CGFloat(y) / CGFloat(size), blue: noisy ? CGFloat.random(in: 0...1) : 0.5, alpha: 1)
                context.fill(CGRect(x: x, y: y, width: 4, height: 4))
            }
        }
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }

    private func rule(folder: URL, steps: [Step]) -> (FolderRule, Automation) {
        let automation = Automation(name: "Test", steps: steps)
        return (FolderRule(folderPath: folder.path, automations: [automation]), automation)
    }

    @Test func convertsJPEGToPNGAndRemovesOriginal() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("shot.jpg")
        try writeImage(to: source, type: .jpeg, noisy: false)
        let facts = try #require(FileFactsReader.facts(for: source, folder: folder))
        let (folderRule, automation) = rule(folder: folder, steps: [.convert(.png)])

        let pipeline = ImagePipeline(router: EngineRouter(engines: [AppleImageEngine()]))
        let record = pipeline.process(file: source, facts: facts, folder: folderRule, automation: automation)

        #expect(record.outcome == .replaced)
        #expect(record.outputKind == .png)
        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("shot.png").path))
        #expect(FileFactsReader.hasMarker(folder.appendingPathComponent("shot.png")))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix(".ultramac-") }
        #expect(leftovers.isEmpty)
    }

    @Test func optimiseSmallerReplacesInPlaceAndMarksResult() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("noisy.jpg")
        try writeImage(to: source, type: .jpeg, noisy: true)
        let facts = try #require(FileFactsReader.facts(for: source, folder: folder))
        let (folderRule, automation) = rule(folder: folder, steps: [.optimise(.smaller)])

        let pipeline = ImagePipeline(router: EngineRouter(engines: [AppleImageEngine()]))
        let record = pipeline.process(file: source, facts: facts, folder: folderRule, automation: automation)

        #expect(record.outcome == .replaced)
        #expect(record.bytesAfter < record.bytesBefore)
        #expect(record.bytesSaved > 0)
        #expect(FileFactsReader.hasMarker(source))
        #expect((record.durationSeconds ?? 0) > 0)
    }

    /// Stands in for the user saving over a file while it is being worked on.
    private struct EditingEngine: ImageEngine {
        let victim: URL
        let id = "editing"
        let displayName = "Editing"
        let isAvailable = true
        func canPerform(_ step: Step, on kind: ImageKind) -> Bool { true }
        func perform(_ step: Step, input: URL, output: URL) throws {
            try Data("x".utf8).write(to: output)
            try Data("the user's newer edit".utf8).write(to: victim)
        }
    }

    @Test func fileSavedOverMidRunKeepsTheNewerVersion() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("noisy.jpg")
        try writeImage(to: source, type: .jpeg, noisy: true)
        let facts = try #require(FileFactsReader.facts(for: source, folder: folder))
        let (folderRule, automation) = rule(folder: folder, steps: [.optimise(.smaller)])

        let record = ImagePipeline(router: EngineRouter(engines: [EditingEngine(victim: source)]))
            .process(file: source, facts: facts, folder: folderRule, automation: automation)

        #expect(record.outcome == .failed)
        #expect(try Data(contentsOf: source) == Data("the user's newer edit".utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["noisy.jpg"])
    }

    @Test func markedFileIsSkipped() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("noisy.jpg")
        try writeImage(to: source, type: .jpeg, noisy: true)
        let facts = try #require(FileFactsReader.facts(for: source, folder: folder))
        let (folderRule, automation) = rule(folder: folder, steps: [.optimise(.smaller)])
        _ = ImagePipeline(router: EngineRouter(engines: [AppleImageEngine()]))
            .process(file: source, facts: facts, folder: folderRule, automation: automation)

        let after = try #require(FileFactsReader.facts(for: source, folder: folder))
        #expect(RuleMatcher.decide(facts: after, rule: folderRule) == .skip(.alreadyOptimised))
    }

    @Test func keepsOriginalWhenResultIsLarger() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("flat.png")
        try writeImage(to: source, type: .png, noisy: false)
        let before = try Data(contentsOf: source)
        let facts = try #require(FileFactsReader.facts(for: source, folder: folder))
        let (folderRule, automation) = rule(folder: folder, steps: [.optimise(.nearLossless), .stripMetadata])

        let pipeline = ImagePipeline(router: EngineRouter(engines: [AppleImageEngine()]))
        let record = pipeline.process(file: source, facts: facts, folder: folderRule, automation: automation)

        if record.outcome == .keptLarger {
            #expect(try Data(contentsOf: source) == before)
            #expect(record.bytesSaved == 0)
        } else {
            // A re-encode that happens to be smaller is a legitimate replace; the file must still be readable.
            #expect(record.outcome == .replaced)
            #expect(FileFactsReader.longEdge(of: source) == 400)
        }
    }
}

@Suite struct EngineRoutingTests {
    @Test func missingPNGQuantFallsBackToAppleEngine() {
        let router = EngineRouter(engines: [PNGQuantEngine(executable: nil), AppleImageEngine()])
        let engine = router.engine(for: .optimise(.nearLossless), on: .png)
        #expect(engine?.id == "apple-imageio")
        #expect(PNGQuantEngine(executable: nil).isAvailable == false)
    }

    @Test func pngQuantOnlyTakesPNGOptimiseSteps() {
        let engine = PNGQuantEngine(executable: URL(fileURLWithPath: "/bin/echo"))
        #expect(engine.canPerform(.optimise(.smaller), on: .png))
        #expect(!engine.canPerform(.optimise(.smaller), on: .jpeg))
        #expect(!engine.canPerform(.convert(.jpeg), on: .png))
    }
}
