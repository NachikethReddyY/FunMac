import Foundation

/// An sRGB color with components from 0 to 1.
public struct RGBA: Codable, Hashable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public static let white = RGBA(r: 1, g: 1, b: 1)
    public static let black = RGBA(r: 0, g: 0, b: 0)
}

/// What fills the canvas behind the screenshots.
public enum Backdrop: Codable, Hashable, Sendable {
    /// Transparent.
    case none
    case solid(RGBA)
    /// Two or more evenly spaced stops. 0 degrees runs left to right and
    /// 90 degrees top to bottom.
    case gradient([RGBA], angleDegrees: Double)
    /// An image passed in at render time.
    case wallpaper
    /// The first screenshot, scaled to fill and blurred.
    case blurred

    /// The gradient new styles use, and the fallback when there is no wallpaper.
    public static let defaultGradient = Backdrop.gradient(
        [RGBA(r: 0.36, g: 0.45, b: 0.95), RGBA(r: 0.72, g: 0.40, b: 0.90)], angleDegrees: 135
    )
}

/// A drawn surround for each screenshot.
public enum ShotFrame: String, Codable, CaseIterable, Sendable {
    case none
    case windowLight
    case windowDark
    case browserLight
    case browserDark
    case phone
    case tablet
    case laptop

    public var title: String {
        switch self {
        case .none: "None"
        case .windowLight: "Window"
        case .windowDark: "Window (Dark)"
        case .browserLight: "Browser"
        case .browserDark: "Browser (Dark)"
        case .phone: "Phone"
        case .tablet: "Tablet"
        case .laptop: "Laptop"
        }
    }

    /// Whether the frame draws a title bar, which a window capture already has.
    public var isWindowChrome: Bool {
        switch self {
        case .windowLight, .windowDark, .browserLight, .browserDark: true
        case .none, .phone, .tablet, .laptop: false
        }
    }
}

/// The size of the finished image.
public enum CanvasSize: Codable, Hashable, Sendable {
    /// The content plus padding.
    case fit
    /// A ratio only, such as 16:9.
    case aspect(width: Int, height: Int)
    /// An exact output size.
    case pixels(width: Int, height: Int)

    public static let presets: [(title: String, size: CanvasSize)] = [
        ("Fit", .fit),
        ("Square", .aspect(width: 1, height: 1)),
        ("16:9", .aspect(width: 16, height: 9)),
        ("4:3", .aspect(width: 4, height: 3)),
        ("9:16 Story", .aspect(width: 9, height: 16)),
        ("X / Twitter 1600×900", .pixels(width: 1600, height: 900)),
        ("Instagram 1080×1350", .pixels(width: 1080, height: 1350)),
        ("LinkedIn 1200×627", .pixels(width: 1200, height: 627)),
        ("Open Graph 1200×630", .pixels(width: 1200, height: 630)),
    ]
}

/// How several screenshots are arranged in one image.
public enum MultiLayout: String, Codable, CaseIterable, Sendable {
    case row
    case column
    case grid

    public var title: String {
        switch self {
        case .row: "Row"
        case .column: "Column"
        case .grid: "Grid"
        }
    }
}

/// A saved look for screenshots.
public struct ShotStyle: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var backdrop: Backdrop
    /// A fraction of the content's long edge, 0 to 0.5.
    public var padding: Double
    /// Points at 1x; multiplied by the render scale.
    public var cornerRadius: Double
    /// 0 draws no shadow, 1 a strong one.
    public var shadow: Double
    public var frame: ShotFrame
    /// Text in the browser frame's address bar.
    public var browserTitle: String
    public var canvas: CanvasSize
    public var layout: MultiLayout
    /// The gap between images, as a fraction of the largest image's long edge.
    public var spacing: Double

    public init(
        id: UUID = UUID(), name: String, backdrop: Backdrop = .defaultGradient, padding: Double = 0.08,
        cornerRadius: Double = 12, shadow: Double = 0.5, frame: ShotFrame = .none, browserTitle: String = "",
        canvas: CanvasSize = .fit, layout: MultiLayout = .row, spacing: Double = 0.04
    ) {
        self.id = id
        self.name = name
        self.backdrop = backdrop
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.shadow = shadow
        self.frame = frame
        self.browserTitle = browserTitle
        self.canvas = canvas
        self.layout = layout
        self.spacing = spacing
    }

    /// The styles offered before any are saved. Their IDs never change, so a
    /// built-in chosen for auto-apply stays chosen.
    public static let builtIns: [ShotStyle] = [
        ShotStyle(id: builtInID(1), name: "Clean"),
        ShotStyle(id: builtInID(2), name: "Plain White", backdrop: .solid(.white), shadow: 0.35),
        ShotStyle(
            id: builtInID(3), name: "Dark Window",
            backdrop: .gradient(
                [RGBA(r: 0.13, g: 0.15, b: 0.22), RGBA(r: 0.28, g: 0.24, b: 0.38)], angleDegrees: 135
            ),
            shadow: 0.7, frame: .windowDark
        ),
        ShotStyle(id: builtInID(4), name: "Phone Mockup", padding: 0.1, frame: .phone),
    ]

    private static func builtInID(_ number: UInt8) -> UUID {
        UUID(uuid: (0x55, 0x4D, 0x53, 0x54, 0x59, 0x4C, 0x40, 0x00, 0x80, 0x00, 0, 0, 0, 0, 0, number))
    }
}

/// How a styled image is written out.
public struct ExportOptions: Codable, Hashable, Sendable {
    public enum Format: String, Codable, CaseIterable, Sendable {
        case png
        case jpeg
    }

    public enum Size: Codable, Hashable, Sendable {
        case original
        case width(Int)
        case longEdge(Int)
        case scale(Double)
    }

    public var format: Format
    public var jpegQuality: Double
    public var size: Size

    public init(format: Format = .png, jpegQuality: Double = 0.9, size: Size = .original) {
        self.format = format
        self.jpegQuality = jpegQuality
        self.size = size
    }
}
