import Foundation
import CoreGraphics
import ImageIO

/// The built-in engine. It reads and writes images entirely through ImageIO and
/// CoreGraphics, so it needs no bundled binaries and works on every supported Mac.
public struct AppleImageEngine: ImageEngine {
    public let id = "apple-imageio"
    public let displayName = "Apple ImageIO"
    public var isAvailable: Bool { true }

    /// Destination identifiers the current OS can actually write. HEIC is not
    /// present on every Mac, so it is checked at runtime rather than assumed.
    private static let writableTypes: Set<String> = {
        let ids = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        return Set(ids)
    }()

    public init() {}

    public func canPerform(_ step: Step, on kind: ImageKind) -> Bool {
        guard destinationType(for: kind) != nil else { return false }
        switch step {
        case .convert(let format):
            return destinationType(for: format.imageKind) != nil
        case .optimise, .downscale, .stripMetadata:
            return true
        }
    }

    public func perform(_ step: Step, input: URL, output: URL) throws {
        let inputKind = ImageKind(pathExtension: input.pathExtension)
        let outputKind = ImageKind(pathExtension: output.pathExtension)
        let outputType = try destinationType(for: outputKind, output: output)

        guard canPerform(step, on: inputKind) else {
            throw EngineError("Apple ImageIO cannot \(describe(step)) a \(input.pathExtension) image")
        }
        switch step {
        case .convert(let format):
            guard outputKind == format.imageKind else {
                throw EngineError(
                    "Converting to \(format.rawValue) requires a .\(format.imageKind.fileExtension) output, got .\(output.pathExtension)"
                )
            }
        case .optimise, .downscale, .stripMetadata:
            guard outputKind == inputKind else {
                throw EngineError(
                    "\(describe(step)) keeps the original format (.\(inputKind.fileExtension)), but the output is .\(output.pathExtension)"
                )
            }
        }
        if case .downscale(let limit) = step, limit <= 0 {
            throw EngineError("Downscale limit must be a positive number of pixels, got \(limit)")
        }

        let source = try readSource(input)
        let image: CGImage
        let bakeOrientation: Bool
        switch step {
        case .downscale(let limit):
            image = try resizedImage(from: source, input: input, maxLongEdge: limit)
            // The thumbnail API applies the source orientation to the pixels.
            bakeOrientation = false
        case .stripMetadata:
            image = try resizedImage(
                from: source,
                input: input,
                maxLongEdge: nativeLongEdge(from: source, input: input)
            )
            bakeOrientation = false
        default:
            image = try fullImage(from: source, input: input)
            bakeOrientation = true
        }

        var properties = encodingProperties(for: outputKind, step: step, source: source)
        if bakeOrientation, let orientation = orientation(from: source) {
            properties[kCGImagePropertyOrientation] = orientation
        }
        try write(image, to: output, type: outputType, properties: properties)
        if case .stripMetadata = step {
            try removeEncoderMetadata(at: output, kind: outputKind)
        }
    }

    // MARK: - Capabilities

    private func destinationType(for kind: ImageKind) -> String? {
        let identifier: String?
        switch kind {
        case .png: identifier = "public.png"
        case .jpeg: identifier = "public.jpeg"
        case .heic: identifier = "public.heic"
        default: return nil
        }
        guard let identifier, Self.writableTypes.contains(identifier) else { return nil }
        return identifier
    }

    private func destinationType(for kind: ImageKind, output: URL) throws -> String {
        guard let type = destinationType(for: kind) else {
            throw EngineError(
                "Unsupported output format '\(output.pathExtension)' for \(output.lastPathComponent); expected png, jpg/jpeg or heic"
            )
        }
        return type
    }

    private func describe(_ step: Step) -> String {
        switch step {
        case .convert(let format): "convert to \(format.rawValue)"
        case .optimise(let quality): "optimise (\(quality.rawValue))"
        case .downscale: "downscale"
        case .stripMetadata: "strip metadata from"
        }
    }

    // MARK: - Decoding

    private func readSource(_ input: URL) throws -> CGImageSource {
        guard FileManager.default.fileExists(atPath: input.path) else {
            throw EngineError("Input image does not exist: \(input.path)")
        }
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else {
            throw EngineError("Could not read an image from \(input.path)")
        }
        return source
    }

    private func fullImage(from source: CGImageSource, input: URL) throws -> CGImage {
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw EngineError("Could not decode the image at \(input.path)")
        }
        return image
    }

    /// Uses ImageIO's thumbnail API so the source orientation is applied to the
    /// pixels. Passing the native long edge as the cap makes this a re-encode at
    /// the same size rather than a scale-up.
    private func resizedImage(from source: CGImageSource, input: URL, maxLongEdge: Int) throws -> CGImage {
        let nativeEdge = nativeLongEdge(from: source, input: input)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxLongEdge, nativeEdge),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw EngineError("Could not resize the image at \(input.path)")
        }
        return image
    }

    private func nativeLongEdge(from source: CGImageSource, input: URL) -> Int {
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? Int,
           let height = properties[kCGImagePropertyPixelHeight] as? Int,
           width > 0, height > 0 {
            return max(width, height)
        }
        return (try? fullImage(from: source, input: input)).map { max($0.width, $0.height) } ?? 1
    }

    private func orientation(from source: CGImageSource) -> Int? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return nil
        }
        return properties[kCGImagePropertyOrientation] as? Int
    }

    // MARK: - Encoding

    private func encodingProperties(for kind: ImageKind, step: Step, source: CGImageSource) -> [CFString: Any] {
        var properties: [CFString: Any] = [:]

        if let quality = compressionQuality(for: kind, step: step) {
            properties[kCGImageDestinationLossyCompressionQuality] = quality
        }
        if case .stripMetadata = step {
            // We never pass source properties through, but this also suppresses
            // any XMP packet the destination would otherwise synthesise.
            properties[kCGImageMetadataShouldExcludeXMP] = true
            properties[kCGImageMetadataShouldExcludeGPS] = true
        } else if let orientation = orientation(from: source) {
            // Full-size decoding does not apply the embedded orientation, so
            // carry it into the output to keep the image visually upright.
            properties[kCGImagePropertyOrientation] = orientation
        }
        return properties
    }

    /// PNG is always lossless. JPEG and HEIC use near-lossless defaults unless
    /// the caller explicitly asked for the smaller, lossier variant.
    private func compressionQuality(for kind: ImageKind, step: Step) -> Double? {
        let smaller: Bool
        if case .optimise(.smaller) = step { smaller = true } else { smaller = false }
        switch kind {
        case .jpeg: return smaller ? 0.75 : 0.92
        case .heic: return smaller ? 0.6 : 0.9
        default: return nil
        }
    }

    private func write(
        _ image: CGImage,
        to output: URL,
        type: String,
        properties: [CFString: Any]
    ) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            output as CFURL,
            type as CFString,
            1,
            nil
        ) else {
            throw EngineError("Could not create an image destination at \(output.path)")
        }
        CGImageDestinationAddImage(destination, image, properties.isEmpty ? nil : properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw EngineError("Could not write the encoded image to \(output.path)")
        }
    }

    /// ImageIO adds small structural EXIF fields (pixel dimensions and colour
    /// space) even when no properties are supplied. A metadata-strip step should
    /// leave no EXIF/XMP container at all, so remove those containers from the
    /// encoded PNG/JPEG. Unrecognised layouts are left untouched rather than
    /// risking damage to the image data.
    private func removeEncoderMetadata(at output: URL, kind: ImageKind) throws {
        let bytes: [UInt8]
        do {
            bytes = Array(try Data(contentsOf: output))
        } catch {
            throw EngineError("Could not read back \(output.path) while removing metadata: \(error.localizedDescription)")
        }
        let cleaned: [UInt8]?
        switch kind {
        case .png: cleaned = stripPNGMetadata(bytes)
        case .jpeg: cleaned = stripJPEGMetadata(bytes)
        default: return
        }
        guard let cleaned else { return }
        do {
            try Data(cleaned).write(to: output)
        } catch {
            throw EngineError("Could not remove metadata from \(output.path): \(error.localizedDescription)")
        }
    }

    private func stripPNGMetadata(_ bytes: [UInt8]) -> [UInt8]? {
        let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        guard bytes.count >= 8, Array(bytes.prefix(8)) == signature else { return nil }

        let removable: Set<String> = ["eXIf", "iTXt", "tEXt", "zTXt"]
        var result = Array(bytes.prefix(8))
        var offset = 8
        while offset + 12 <= bytes.count {
            let length = Int(uint32BE(bytes, offset))
            guard length <= bytes.count - offset - 12 else { return nil }
            let type = String(bytes: bytes[offset + 4 ..< offset + 8], encoding: .ascii) ?? ""
            let end = offset + 12 + length
            if !removable.contains(type) {
                result.append(contentsOf: bytes[offset ..< end])
            }
            offset = end
            if type == "IEND" { break }
        }
        guard offset == bytes.count else { return nil }
        return result
    }

    private func stripJPEGMetadata(_ bytes: [UInt8]) -> [UInt8]? {
        guard bytes.count >= 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else { return nil }

        var result = Array(bytes.prefix(2))
        var offset = 2
        while offset < bytes.count {
            while offset < bytes.count && bytes[offset] == 0xFF { offset += 1 }
            guard offset < bytes.count else { return nil }
            let marker = bytes[offset]
            offset += 1

            if marker == 0xD9 { // EOI
                result.append(0xFF)
                result.append(marker)
                result.append(contentsOf: bytes[offset...])
                return result
            }
            if marker == 0x01 || (0xD0 ... 0xD7).contains(marker) { // standalone markers
                result.append(0xFF)
                result.append(marker)
                continue
            }

            guard offset + 2 <= bytes.count else { return nil }
            let length = Int(uint16BE(bytes, offset))
            guard length >= 2, offset + length <= bytes.count else { return nil }
            let end = offset + length

            if marker == 0xDA { // SOS: scan data follows and must be copied verbatim
                result.append(0xFF)
                result.append(marker)
                result.append(contentsOf: bytes[offset...])
                return result
            }
            // APP1/APP2/APP13 and COM carry EXIF, XMP and IPTC.
            if marker != 0xE1, marker != 0xE2, marker != 0xED, marker != 0xFE {
                result.append(0xFF)
                result.append(marker)
                result.append(contentsOf: bytes[offset ..< end])
            }
            offset = end
        }
        return nil
    }

    private func uint16BE(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
    }

    private func uint32BE(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }
}
