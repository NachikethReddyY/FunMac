import AppKit
import CoreGraphics

/// Captures a region while scrolling it, then joins the frames into one tall
/// image. Frames are aligned by ``ScrollStitcher``.
public enum ScrollCapture {
    /// One row signature per pixel row of `image`, top row first. Rows are
    /// downsampled to 64 grayscale samples before hashing.
    public static func rowSignatures(_ image: CGImage) -> [UInt64] {
        let width = 64
        let height = image.height
        guard height > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: width * height)
        return buffer.withUnsafeMutableBytes { raw -> [UInt64] in
            guard let context = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return [] }
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return (0..<height).map { row in
                let rowBytes = UnsafeRawBufferPointer(rebasing: raw[(row * width)..<((row + 1) * width)])
                return ScrollStitcher.signature(ofRow: rowBytes)
            }
        }
    }

    /// `first`, followed by the new rows of each later frame. Each piece is
    /// `(frame, overlap)`: the frame's first `overlap` rows repeat the content
    /// above, so only its rows from `overlap` down are added.
    public static func composite(first: CGImage, pieces: [(frame: CGImage, overlap: Int)]) -> CGImage? {
        let width = first.width
        let newRows = pieces.map { max(0, $0.frame.height - $0.overlap) }
        let totalHeight = first.height + newRows.reduce(0, +)
        guard width > 0, totalHeight > 0,
              let context = CGContext(
                data: nil,
                width: width,
                height: totalHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }

        // Core Graphics rows start at the bottom; `top` counts down from the top.
        context.draw(first, in: CGRect(x: 0, y: totalHeight - first.height, width: width, height: first.height))
        var top = first.height
        for (index, piece) in pieces.enumerated() {
            let rows = newRows[index]
            guard rows > 0,
                  let bottomPart = piece.frame.cropping(to: CGRect(
                    x: 0, y: piece.overlap, width: piece.frame.width, height: rows
                  )) else { continue }
            context.draw(bottomPart, in: CGRect(x: 0, y: totalHeight - top - rows, width: width, height: rows))
            top += rows
        }
        return context.makeImage()
    }

    /// Captures `rect` on `screen` repeatedly while scrolling it down, then joins the frames.
    @MainActor
    public static func capture(
        region rect: CGRect,
        on screen: NSScreen,
        maxFrames: Int = 40
    ) async throws -> CGImage {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return try await stitch(
            viewportHeight: Int(CaptureGeometry.pixelSize(for: rect, scale: screen.backingScaleFactor).height),
            scroll: { pixels in scroll(by: pixels, at: center, on: screen) },
            captureFrame: { try await ScreenCapturer.captureRegion(rect, on: screen) },
            wait: { try await Task.sleep(for: .milliseconds(550)) },
            maxFrames: maxFrames
        )
    }

    /// The scrolling loop, with its steps passed in so it can be tested.
    ///
    /// Each frame is matched against the one before it. When the match fails
    /// (the page moved too far, or was still moving), the page is scrolled back,
    /// the step is halved, and the frame is tried again. Two failures in a row
    /// end the capture, as does a frame that no longer moves: the end of the page.
    @MainActor
    public static func stitch(
        viewportHeight: Int,
        scroll: (Int32) -> Void,
        captureFrame: () async throws -> CGImage,
        wait: () async throws -> Void,
        maxFrames: Int = 40
    ) async throws -> CGImage {
        let first = try await captureFrame()
        var previousRows = rowSignatures(first)
        var pieces: [(frame: CGImage, overlap: Int)] = []
        let minimumOverlap = max(8, first.height / 10)
        var amount = 0.6
        var misses = 0

        var frames = 1
        while frames < max(1, maxFrames) {
            let step = Int32(Double(viewportHeight) * amount)
            scroll(-step)
            try await wait()
            let next = try await captureFrame()
            let nextRows = rowSignatures(next)
            if let overlap = ScrollStitcher.overlap(previous: previousRows, next: nextRows, minimumOverlap: minimumOverlap) {
                misses = 0
                if overlap >= next.height { break }
                pieces.append((frame: next, overlap: overlap))
                previousRows = nextRows
                frames += 1
            } else {
                // Undo the scroll, then try a smaller one.
                scroll(step)
                try await wait()
                misses += 1
                amount *= 0.5
                if misses >= 3 || amount < 0.05 { break }
            }
        }
        return composite(first: first, pieces: pieces) ?? first
    }

    /// Moves the pointer over `point` and posts a scroll wheel event there.
    @MainActor
    static func scroll(by pixels: Int32, at point: CGPoint, on screen: NSScreen) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let global = CGPoint(
            x: screen.frame.minX + point.x,
            y: primaryHeight - (screen.frame.minY + point.y)
        )
        CGWarpMouseCursorPosition(global)
        guard let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 1,
            wheel1: pixels,
            wheel2: 0,
            wheel3: 0
        ) else { return }
        event.location = global
        event.post(tap: .cghidEventTap)
    }
}
