import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import UltraMacCore

struct StyleCommandTests {
    @Test func parsesEveryOption() throws {
        let command = try StyleCommand.parse(
            ["--style", "Plain White", "--output", "out", "--format", "jpg", "--width", "800", "--combine", "a.png", "b.png"]
        ).get()
        #expect(command == StyleCommand(styleName: "Plain White", output: "out", format: .jpeg, width: 800,
                                        inputs: ["a.png", "b.png"], combine: true))
        #expect(try StyleCommand.parse(["--style", "--format", "png", "a.png"]).get().styleName == nil)
        #expect(try StyleCommand.parse(["--style", "--help"]).get().help)
        #expect(try StyleCommand.parse(["--style", "x", "--", "--odd.png"]).get().inputs == ["--odd.png"])
        #expect(StyleCommand.isStyleInvocation(["--style"]))
        #expect(!StyleCommand.isStyleInvocation(["--other"]))
    }

    @Test func reportsEachError() {
        let cases: [([String], StyleCommandError)] = [
            (["--style", "x"], .noInputs),
            (["--output"], .missingValue("--output")),
            (["--format"], .missingValue("--format")),
            (["--width", "--combine"], .missingValue("--width")),
            (["--format", "gif", "a.png"], .invalidFormat("gif")),
            (["--width", "wide", "a.png"], .invalidWidth("wide")),
            (["--width", "0", "a.png"], .invalidWidth("0")),
            (["--shout", "a.png"], .unknownOption("--shout")),
        ]
        for (arguments, error) in cases {
            #expect(StyleCommand.parse(arguments) == .failure(error))
        }
    }

    private func workspace() throws -> (folder: URL, input: URL, defaults: UserDefaults, suite: String) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("StyleCommandTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let context = try #require(CGContext(
            data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        let input = folder.appendingPathComponent("shot.png")
        let image = try #require(context.makeImage())
        try #require(ImageEncoder.encode(image, as: .png)).write(to: input)
        let suite = "StyleCommandTests.\(UUID().uuidString)"
        return (folder, input, try #require(UserDefaults(suiteName: suite)), suite)
    }

    private func load(_ url: URL) throws -> CGImage {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    @Test func writesNextToTheInputWithoutOverwriting() throws {
        let (folder, input, defaults, suite) = try workspace()
        defer {
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: suite)
        }
        let original = try Data(contentsOf: input)
        #expect(StyleCommand.run(["--style", "clean", input.path], defaults: defaults) == 0)
        #expect(StyleCommand.run(["--style", "Clean", input.path], defaults: defaults) == 0)
        #expect(try load(folder.appendingPathComponent("shot styled.png")).width == 232)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("shot styled 2.png").path))
        // Naming the input as the output keeps it and writes beside it.
        #expect(StyleCommand.run(["--style", "--output", input.path, input.path], defaults: defaults) == 0)
        #expect(try Data(contentsOf: input) == original)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("shot 2.png").path))
    }

    @Test func writesJPEGWithoutAlpha() throws {
        let (folder, input, defaults, suite) = try workspace()
        defer {
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: suite)
        }
        let output = folder.appendingPathComponent("exports")
        let status = StyleCommand.run(
            ["--style", "Clean", "--format", "jpeg", "--width", "116", "--output", output.path, input.path],
            defaults: defaults
        )
        #expect(status == 0)
        let written = try load(output.appendingPathComponent("shot styled.jpg"))
        #expect(written.width == 116)
        #expect([CGImageAlphaInfo.none, .noneSkipLast, .noneSkipFirst].contains(written.alphaInfo))
    }

    @Test func failuresReturnTheirExitCodes() throws {
        let (folder, input, defaults, suite) = try workspace()
        defer {
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: suite)
        }
        #expect(StyleCommand.run(["--style", "No Such Style", input.path], defaults: defaults) == 2)
        #expect(StyleCommand.run(["--style"], defaults: defaults) == 2)
        #expect(StyleCommand.run(["--style", "--output", folder.appendingPathComponent("one.png").path, input.path, input.path], defaults: defaults) == 2)
        #expect(StyleCommand.run(["--style", "--", folder.appendingPathComponent("missing.png").path], defaults: defaults) == 1)
    }
}
