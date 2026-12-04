import AppKit
import SwiftUI

/// A GIF that plays, fitted into whatever space SwiftUI gives it.
struct AnimatedGIFView: NSViewRepresentable {
    let data: Data
    let animates: Bool

    init(data: Data, animates: Bool) {
        self.data = data
        self.animates = animates
    }

    func makeNSView(context: Context) -> GIFImageView {
        let view = GIFImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        for axis in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            view.setContentHuggingPriority(.defaultLow, for: axis)
            view.setContentCompressionResistancePriority(.defaultLow, for: axis)
        }
        view.show(data, animates: animates)
        return view
    }

    func updateNSView(_ view: GIFImageView, context: Context) {
        view.show(data, animates: animates)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: GIFImageView, context: Context) -> CGSize? {
        let size = proposal.replacingUnspecifiedDimensions()
        return CGSize(
            width: size.width.isFinite ? size.width : 10,
            height: size.height.isFinite ? size.height : 10
        )
    }

    static func dismantleNSView(_ view: GIFImageView, coordinator: ()) {
        view.release()
    }
}

final class GIFImageView: NSImageView {
    private var shown: Data?

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    /// Clicks and hovers belong to the SwiftUI views around this one.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Decodes only when the bytes change, so updates do not restart playback.
    func show(_ data: Data, animates: Bool) {
        if data != shown {
            shown = data
            image = NSImage(data: data)
        }
        if self.animates != animates { self.animates = animates }
    }

    func release() {
        animates = false
        image = nil
        shown = nil
    }
}
