import CoreGraphics
import Foundation
import ImageIO

public enum StyleCommandError: Error, Equatable, Sendable {
    case missingValue(String)
    case unknownOption(String)
    case invalidFormat(String)
    case invalidWidth(String)
    case noInputs

    public var message: String {
        switch self {
        case .missingValue(let option): "\(option) needs a value."
        case .unknownOption(let option): "Unknown option \(option)."
        case .invalidFormat(let value): "Unknown format \(value). Use png or jpeg."
        case .invalidWidth(let value): "\(value) is not a width in pixels."
        case .noInputs: "No images were given."
        }
    }
}

/// Styles images from the command line, for Shortcuts, Automator and Folder
/// Actions. It renders with CoreGraphics only and starts no app UI.
public struct StyleCommand: Equatable, Sendable {
    public var styleName: String?
    public var output: String?
    public var format: ExportOptions.Format?
    public var width: Int?
    public var inputs: [String]
    /// All inputs in one image, arranged by the style's layout.
    public var combine: Bool
    public var help: Bool

    public init(
        styleName: String? = nil, output: String? = nil, format: ExportOptions.Format? = nil,
        width: Int? = nil, inputs: [String] = [], combine: Bool = false, help: Bool = false
    ) {
        self.styleName = styleName
        self.output = output
        self.format = format
        self.width = width
        self.inputs = inputs
        self.combine = combine
        self.help = help
    }

    public static let usage = """
        Usage: UltraMac --style [<name>] [--output <file or folder>] [--format png|jpeg]
                        [--width <px>] [--combine] <image>…
        Without a name, the style applied to new captures is used, else the first built-in one.
        """

    public static func isStyleInvocation(_ arguments: [String]) -> Bool {
        arguments.contains("--style")
    }

    /// Parses the arguments after the executable. `--` ends the options.
    public static func parse(_ arguments: [String]) -> Result<StyleCommand, StyleCommandError> {
        var command = StyleCommand()
        var rest = arguments[...]
        func value() -> String? {
            guard let next = rest.first, !next.hasPrefix("--") else { return nil }
            rest.removeFirst()
            return next
        }
        while let argument = rest.popFirst() {
            switch argument {
            case "--style":
                let name = value()
                command.styleName = name?.isEmpty == true ? nil : name
            case "--output":
                guard let path = value(), !path.isEmpty else { return .failure(.missingValue(argument)) }
                command.output = path
            case "--format":
                guard let name = value() else { return .failure(.missingValue(argument)) }
                switch name.lowercased() {
                case "png": command.format = .png
                case "jpeg", "jpg": command.format = .jpeg
                default: return .failure(.invalidFormat(name))
                }
            case "--width":
                guard let text = value() else { return .failure(.missingValue(argument)) }
                guard let width = Int(text), width > 0 else { return .failure(.invalidWidth(text)) }
                command.width = width
            case "--combine":
                command.combine = true
            case "--help":
                command.help = true
            case "--":
                command.inputs += rest
                rest = []
            default:
                if argument.hasPrefix("--") { return .failure(.unknownOption(argument)) }
                command.inputs.append(argument)
            }
        }
        if command.inputs.isEmpty, !command.help { return .failure(.noInputs) }
        return .success(command)
    }

    /// Runs the command and returns the exit code: 0 for success, 1 when a file
    /// cannot be read or written, 2 for bad arguments. Prints each file written.
    public static func run(_ arguments: [String], defaults: UserDefaults = .standard) -> Int32 {
        let command: StyleCommand
        switch parse(arguments) {
        case .success(let parsed): command = parsed
        case .failure(let error): return fail(error.message, code: 2)
        }
        if command.help {
            print(usage)
            return 0
        }

        let styles = StyleStore.load(defaults: defaults)
        let style: ShotStyle
        if let name = command.styleName {
            guard let found = styles.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
                return fail("There is no style named \(name).", code: 2)
            }
            style = found
        } else {
            let auto = StyleStore.loadAutoStyleID(defaults: defaults)
            style = styles.first { $0.id == auto } ?? ShotStyle.builtIns[0]
        }

        let inputs = command.inputs.map { URL(fileURLWithPath: $0).standardizedFileURL }
        let groups = command.combine ? [inputs] : inputs.map { [$0] }
        let destination = command.output.map { URL(fileURLWithPath: $0).standardizedFileURL }
        var outputIsFile = false
        if let destination, let path = command.output {
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: destination.path, isDirectory: &isDirectory)
            outputIsFile = !isDirectory.boolValue && !path.hasSuffix("/")
                && (exists || !destination.pathExtension.isEmpty)
            if outputIsFile, groups.count > 1 {
                return fail("--output must be a folder when there are several images.", code: 2)
            }
        }

        var options = ExportOptions()
        if let format = command.format {
            options.format = format
        } else if outputIsFile, let destination, ImageFormat.forExtension(destination.pathExtension) == .jpeg {
            options.format = .jpeg
        }
        if let width = command.width { options.size = .width(width) }

        var status: Int32 = 0
        for group in groups {
            var images: [CGImage] = []
            for url in group {
                guard let image = loadImage(url) else {
                    status = fail("Cannot read \(url.path).", code: 1)
                    break
                }
                images.append(image)
            }
            guard images.count == group.count else { continue }
            guard let rendered = ShotComposer.render(images, style: style),
                  let data = ShotExport.data(rendered, options: options) else {
                status = fail("Cannot style \(group[0].path).", code: 1)
                continue
            }
            let name = "\(group[0].deletingPathExtension().lastPathComponent) styled"
            let target: URL
            if let destination, outputIsFile {
                target = destination
            } else {
                let folder = destination ?? group[0].deletingLastPathComponent()
                target = folder.appendingPathComponent("\(name).\(ShotExport.fileExtension(options))")
            }
            do {
                print(try write(data, to: target).path)
            } catch {
                status = fail("Cannot write \(target.path): \(error.localizedDescription)", code: 1)
            }
        }
        return status
    }

    private static func fail(_ message: String, code: Int32) -> Int32 {
        FileHandle.standardError.write(Data("UltraMac: \(message)\n".utf8))
        return code
    }

    /// Writes without replacing anything, adding " 2", " 3"… to a taken name.
    private static func write(_ data: Data, to target: URL) throws -> URL {
        let folder = target.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stem = target.deletingPathExtension().lastPathComponent
        let suffix = target.pathExtension.isEmpty ? "" : ".\(target.pathExtension)"
        var candidate = target
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(stem) \(number)\(suffix)")
            number += 1
        }
        try data.write(to: candidate, options: .withoutOverwriting)
        return candidate
    }

    /// The image in a file, turned upright if its metadata says it is rotated.
    static func loadImage(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        guard let orientation = properties?[kCGImagePropertyOrientation] as? Int, orientation != 1 else { return image }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(image.width, image.height),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) ?? image
    }
}
