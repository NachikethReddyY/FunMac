import Foundation
import Testing
import CoreGraphics
import ImageIO
@testable import UltraMacCore

struct AppleImageEngineTests {
    private enum TestIssue: Error, CustomStringConvertible {
        case image(String)

        var description: String {
            switch self {
            case .image(let message): message
            }
        }
    }

    private var heicWritable: Bool {
        (CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []).contains("public.heic")
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppleImageEngineTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    private func makePNG(
        at url: URL,
        width: Int,
        height: Int,
        properties: [CFString: Any]? = nil
    ) throws -> Data {
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw TestIssue.image("Could not create a test bitmap context") }

        context.setFillColor(red: 0.15, green: 0.35, blue: 0.75, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(red: 0.95, green: 0.25, blue: 0.1, alpha: 1)
        context.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        guard let image = context.makeImage() else { throw TestIssue.image("Could not make a test image") }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            throw TestIssue.image("Could not create a PNG destination for the fixture")
        }
        if let properties {
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        } else {
            CGImageDestinationAddImage(destination, image, nil)
        }
        guard CGImageDestinationFinalize(destination) else {
            throw TestIssue.image("Could not finalize the PNG fixture")
        }
        let bytes = data as Data
        try bytes.write(to: url)
        return bytes
    }

    private func properties(of url: URL) throws -> [CFString: Any] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            throw TestIssue.image("Could not read properties from \(url.path)")
        }
        return properties
    }

    @discardableResult
    private func assertReadable(_ url: URL, expectedType: String) throws -> (width: Int, height: Int) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            throw TestIssue.image("Output is not a readable image: \(url.path)")
        }
        #expect((CGImageSourceGetType(source) as String?) == expectedType)
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw TestIssue.image("Output image has no pixels: \(url.path)")
        }
        return (image.width, image.height)
    }

    @Test func engineIdentityAndAvailability() {
        let engine = AppleImageEngine()
        #expect(engine.id == "apple-imageio")
        #expect(engine.displayName == "Apple ImageIO")
        #expect(engine.isAvailable)
    }

    @Test func capabilitiesFollowRuntimeFormats() {
        let engine = AppleImageEngine()
        #expect(engine.canPerform(.convert(.png), on: .jpeg))
        #expect(engine.canPerform(.convert(.jpeg), on: .png))
        #expect(engine.canPerform(.convert(.heic), on: .png) == heicWritable)
        #expect(!engine.canPerform(.convert(.png), on: .other))
        #expect(engine.canPerform(.optimise(.nearLossless), on: .png))
        #expect(engine.canPerform(.optimise(.smaller), on: .jpeg))
        #expect(engine.canPerform(.downscale(maxLongEdge: 32), on: .png))
        #expect(engine.canPerform(.stripMetadata, on: .png))
    }

    @Test func convertProducesReadableImagesAndDoesNotTouchInput() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("input.png")
        let original = try makePNG(at: input, width: 80, height: 40)
        let engine = AppleImageEngine()

        let cases: [(OutputFormat, String)] = [
            (.png, "public.png"),
            (.jpeg, "public.jpeg"),
        ]
        for (format, type) in cases {
            let output = directory.appendingPathComponent("converted.\(format.imageKind.fileExtension)")
            try engine.perform(.convert(format), input: input, output: output)
            let size = try assertReadable(output, expectedType: type)
            #expect(size.width == 80)
            #expect(size.height == 40)
            #expect(try Data(contentsOf: input) == original)
        }

        if heicWritable {
            let output = directory.appendingPathComponent("converted.heic")
            try engine.perform(.convert(.heic), input: input, output: output)
            let size = try assertReadable(output, expectedType: "public.heic")
            #expect(size.width == 80)
            #expect(size.height == 40)
            #expect(try Data(contentsOf: input) == original)
        }
    }

    @Test func optimiseKeepsFormatForBothQualityLevels() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("input.png")
        let original = try makePNG(at: input, width: 80, height: 40)
        let engine = AppleImageEngine()

        let lossless = directory.appendingPathComponent("lossless.png")
        try engine.perform(.optimise(.nearLossless), input: input, output: lossless)
        let pngSize = try assertReadable(lossless, expectedType: "public.png")
        #expect(pngSize.width == 80 && pngSize.height == 40)

        let jpegSource = directory.appendingPathComponent("source.jpg")
        try engine.perform(.convert(.jpeg), input: input, output: jpegSource)
        let smaller = directory.appendingPathComponent("smaller.jpg")
        try engine.perform(.optimise(.smaller), input: jpegSource, output: smaller)
        let jpegSize = try assertReadable(smaller, expectedType: "public.jpeg")
        #expect(jpegSize.width == 80 && jpegSize.height == 40)

        if heicWritable {
            let heicSource = directory.appendingPathComponent("source.heic")
            try engine.perform(.convert(.heic), input: input, output: heicSource)
            let heicOutput = directory.appendingPathComponent("optimised.heic")
            try engine.perform(.optimise(.nearLossless), input: heicSource, output: heicOutput)
            let heicSize = try assertReadable(heicOutput, expectedType: "public.heic")
            #expect(heicSize.width == 80 && heicSize.height == 40)
        }
        #expect(try Data(contentsOf: input) == original)
    }

    @Test func downscaleReducesTheLongEdgeAndNeverEnlarges() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("input.png")
        let original = try makePNG(at: input, width: 80, height: 40)
        let engine = AppleImageEngine()

        let smaller = directory.appendingPathComponent("smaller.png")
        try engine.perform(.downscale(maxLongEdge: 32), input: input, output: smaller)
        let reduced = try assertReadable(smaller, expectedType: "public.png")
        #expect(max(reduced.width, reduced.height) <= 32)
        #expect(max(reduced.width, reduced.height) < 80)

        let unchanged = directory.appendingPathComponent("unchanged.png")
        try engine.perform(.downscale(maxLongEdge: 500), input: input, output: unchanged)
        let native = try assertReadable(unchanged, expectedType: "public.png")
        #expect(native.width == 80 && native.height == 40)

        #expect(try Data(contentsOf: input) == original)
    }

    @Test func stripMetadataAlsoRemovesSyntheticEXIFFromJPEG() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("source.png")
        try makePNG(at: source, width: 60, height: 30)
        let jpeg = directory.appendingPathComponent("tagged.jpg")
        try AppleImageEngine().perform(.convert(.jpeg), input: source, output: jpeg)

        let output = directory.appendingPathComponent("clean.jpg")
        try AppleImageEngine().perform(.stripMetadata, input: jpeg, output: output)
        let properties = try properties(of: output)
        #expect(properties[kCGImagePropertyExifDictionary] == nil)
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
        #expect(properties[kCGImagePropertyTIFFDictionary] == nil)
        let size = try assertReadable(output, expectedType: "public.jpeg")
        #expect(size.width == 60 && size.height == 30)
    }

    @Test func unreadableInputAndUnsupportedOutputThrowReadableErrors() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let broken = directory.appendingPathComponent("broken.png")
        try Data("not an image".utf8).write(to: broken)
        let engine = AppleImageEngine()

        do {
            try engine.perform(.optimise(.nearLossless), input: broken, output: directory.appendingPathComponent("out.png"))
            #expect(Bool(false), "Expected an error for unreadable input")
        } catch let error as EngineError {
            #expect(error.message.contains("Could not read an image"))
        }

        let input = directory.appendingPathComponent("input.png")
        try makePNG(at: input, width: 20, height: 10)
        do {
            try engine.perform(.convert(.png), input: input, output: directory.appendingPathComponent("out.tiff"))
            #expect(Bool(false), "Expected an error for an unsupported output format")
        } catch let error as EngineError {
            #expect(error.message.contains("Unsupported output format"))
        }
    }

    @Test func stripMetadataRemovesFieldsAndKeepsOrientationCorrect() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("tagged.png")
        let original = try makePNG(
            at: input,
            width: 80,
            height: 40,
            properties: [
                kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "secret"],
                kCGImagePropertyGPSDictionary: [
                    kCGImagePropertyGPSLatitude: 51.5,
                    kCGImagePropertyGPSLatitudeRef: "N",
                ],
                kCGImagePropertyTIFFDictionary: [
                    kCGImagePropertyTIFFMake: "TestCamera",
                    kCGImagePropertyTIFFOrientation: 6,
                ],
            ]
        )
        let before = try properties(of: input)
        #expect(before[kCGImagePropertyExifDictionary] != nil)
        #expect(before[kCGImagePropertyGPSDictionary] != nil)
        #expect(before[kCGImagePropertyTIFFDictionary] != nil)

        let output = directory.appendingPathComponent("clean.png")
        try AppleImageEngine().perform(.stripMetadata, input: input, output: output)
        let after = try properties(of: output)
        #expect(after[kCGImagePropertyExifDictionary] == nil)
        #expect(after[kCGImagePropertyGPSDictionary] == nil)
        #expect(after[kCGImagePropertyTIFFDictionary] == nil)

        // Orientation 6 rotates the displayed image, so the baked-in pixels swap.
        let size = try assertReadable(output, expectedType: "public.png")
        #expect(size.width == 40 && size.height == 80)
        #expect(try Data(contentsOf: input) == original)
    }
}
