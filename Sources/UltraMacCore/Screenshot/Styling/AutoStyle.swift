import CoreGraphics
import Foundation

/// The rules for styling a capture as it is taken.
enum AutoStyle {
    /// A cut-out is meant to stay without a background.
    static func applies(to kind: CaptureKind) -> Bool {
        switch kind {
        case .region, .window, .fullScreen, .scroll: true
        case .cutOut: false
        }
    }

    /// A window capture already has its own title bar, so a drawn one is left off.
    static func effectiveStyle(_ style: ShotStyle, for kind: CaptureKind) -> ShotStyle {
        guard kind == .window, style.frame.isWindowChrome else { return style }
        var adjusted = style
        adjusted.frame = .none
        return adjusted
    }

    /// The kind whose saved format a styled capture uses. A transparent result
    /// is saved like a cut-out, which is always PNG.
    static func savingKind(_ kind: CaptureKind, styledWith style: ShotStyle) -> CaptureKind {
        style.backdrop == Backdrop.none ? .cutOut : kind
    }
}

/// A smaller, otherwise identical rendering for the style editor.
enum StylePreview {
    /// The longest side a preview is rendered at.
    static let maxEdge: CGFloat = 2400

    /// How much to shrink everything so the canvas fits `maxEdge`.
    static func factor(for imageSizes: [CGSize], style: ShotStyle, scale: CGFloat, maxEdge: CGFloat = maxEdge) -> CGFloat {
        // Without the limit on ratio canvases: shrunken screenshots fall under it, so it would not shrink them.
        guard let canvas = ShotComposer.canvasSize(
            for: imageSizes, style: style, scale: scale, ratioLimit: .infinity
        ) else { return 1 }
        return min(1, maxEdge / max(canvas.width, canvas.height, 1))
    }

    /// The style to draw shrunken screenshots with: an exact-pixel canvas shrinks with them.
    static func style(_ style: ShotStyle, shrunkBy factor: CGFloat) -> ShotStyle {
        guard factor < 1, case .pixels(let width, let height) = style.canvas else { return style }
        var shrunk = style
        shrunk.canvas = .pixels(
            width: max(1, Int((CGFloat(width) * factor).rounded())),
            height: max(1, Int((CGFloat(height) * factor).rounded()))
        )
        return shrunk
    }
}

/// The "1×, 2×, 3×" export sizes: pixels per point, whatever the screen captured at.
enum ExportMultiple {
    static func factor(_ multiple: Int, captureScale: CGFloat) -> Double {
        Double(multiple) / Double(max(captureScale, 1))
    }

    /// The multiple a stored factor stands for, if it is one of those offered.
    static func multiple(for factor: Double, captureScale: CGFloat) -> Int? {
        (1...3).first { abs(Self.factor($0, captureScale: captureScale) - factor) < 0.001 }
    }
}
