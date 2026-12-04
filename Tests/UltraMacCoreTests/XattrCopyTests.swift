import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import UltraMacCore

@Suite struct XattrCopyTests {
    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ultramac-xattr-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func set(_ name: String, _ value: String, on url: URL) {
        let bytes = Array(value.utf8)
        #expect(setxattr(url.path, name, bytes, bytes.count, 0, 0) == 0)
    }

    private func get(_ name: String, from url: URL) -> String? {
        XattrCopy.value(of: name, at: url).map { String(decoding: $0, as: UTF8.self) }
    }

    @Test func copiesEveryAttributeExceptTheMarker() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("a"), destination = folder.appendingPathComponent("b")
        try Data("a".utf8).write(to: source)
        try Data("b".utf8).write(to: destination)
        set("com.ultramac.test", "kept", on: source)
        set("com.ultramac.test.empty", "", on: source)
        FileFactsReader.setMarker(source)

        XattrCopy.copyAll(from: source, to: destination)

        #expect(get("com.ultramac.test", from: destination) == "kept")
        #expect(get("com.ultramac.test.empty", from: destination) == "")
        #expect(!FileFactsReader.hasMarker(destination))
    }

    @Test(arguments: [Step.optimise(.smaller), Step.convert(.png)])
    func processedFileKeepsItsAttributes(step: Step) throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("shot.jpg")
        try writeNoise(to: source)
        set("com.apple.metadata:kMDItemIsScreenCapture", "true", on: source)
        set("com.ultramac.test.custom", "mine", on: source)
        let facts = try #require(FileFactsReader.facts(for: source, folder: folder))
        let automation = Automation(name: "Test", steps: [step])
        let rule = FolderRule(folderPath: folder.path, automations: [automation])

        let done = ImagePipeline(router: EngineRouter(engines: [AppleImageEngine()]))
            .run(file: source, facts: facts, folder: rule, automation: automation)

        #expect(done.record.outcome == .replaced)
        #expect(XattrCopy.value(of: "com.apple.metadata:kMDItemIsScreenCapture", at: done.output) != nil)
        #expect(get("com.ultramac.test.custom", from: done.output) == "mine")
        #expect(FileFactsReader.hasMarker(done.output))
    }

    private func writeNoise(to url: URL) throws {
        let size = 400
        let context = try #require(CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        for x in stride(from: 0, to: size, by: 4) {
            for y in stride(from: 0, to: size, by: 4) {
                context.setFillColor(red: .random(in: 0...1), green: .random(in: 0...1), blue: .random(in: 0...1), alpha: 1)
                context.fill(CGRect(x: x, y: y, width: 4, height: 4))
            }
        }
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 1.0] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
    }
}
