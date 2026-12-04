// The capture-rectangle reader and the flight animation are adapted from
// Tendedero (https://github.com/alejandrobujan/tendedero), MIT License,
// Copyright (c) 2026 Alejandro Buján. See THIRD_PARTY_NOTICES.md.

import AppKit
import QuartzCore

/// macOS writes the captured area onto each screenshot as an extended
/// attribute: four numbers in global points, origin at the top left of the
/// main display. Returns it in AppKit screen coordinates, or nil when absent.
func clotheslineCaptureRect(of url: URL, primaryScreenHeight: CGFloat) -> CGRect? {
    let name = "com.apple.metadata:kMDItemScreenCaptureGlobalRect"
    let data: Data? = url.withUnsafeFileSystemRepresentation { path in
        guard let path else { return nil }
        let size = getxattr(path, name, nil, 0, 0, 0)
        guard size > 0 else { return nil }
        var buffer = Data(count: size)
        let read = buffer.withUnsafeMutableBytes { getxattr(path, name, $0.baseAddress, size, 0, 0) }
        return read == size ? buffer : nil
    }
    guard let data else { return nil }
    return parseCaptureRect(data, primaryScreenHeight: primaryScreenHeight)
}

/// The pure part of the reader, so it can be tested: a property list of four numbers.
func parseCaptureRect(_ data: Data, primaryScreenHeight: CGFloat) -> CGRect? {
    guard let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [NSNumber],
          values.count == 4 else { return nil }
    let rect = CGRect(
        x: CGFloat(truncating: values[0]),
        y: CGFloat(truncating: values[1]),
        width: CGFloat(truncating: values[2]),
        height: CGFloat(truncating: values[3])
    )
    guard rect.width > 2, rect.height > 2 else { return nil }
    return CaptureGeometry.appKitRect(fromTopLeftGlobal: rect, primaryScreenHeight: primaryScreenHeight)
}

/// A captured image lifting off where it was taken and flying up to its place
/// on the line. It shrinks into the card size and tilts into place on the way,
/// so nothing changes when it lands.
@MainActor
final class ClotheslineFlight {
    static let duration: CFTimeInterval = 0.65
    /// How high the arc rises halfway, in points.
    private static let arc: CGFloat = 40

    private let window: NSWindow
    private let photo = CALayer()
    private var completion: (() -> Void)?

    /// - Parameters:
    ///   - from: where the capture was taken, in AppKit screen coordinates.
    ///   - to: the card's centre on the line, in AppKit screen coordinates.
    init(image: CGImage, from: CGRect, to: CGPoint, on screen: NSScreen, tiltDegrees: CGFloat) {
        let origin = screen.frame.origin
        window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]

        let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        root.wantsLayer = true
        window.contentView = root

        let start = CGPoint(x: from.midX - origin.x, y: from.midY - origin.y)
        let end = CGPoint(x: to.x - origin.x, y: to.y - origin.y)
        let control = CGPoint(x: (start.x + end.x) / 2, y: max(start.y, end.y) + Self.arc)

        photo.contents = image
        photo.contentsGravity = .resizeAspect
        photo.cornerRadius = 4
        photo.shadowOpacity = 0.4
        photo.shadowRadius = 6
        photo.shadowOffset = CGSize(width: 0, height: -3)
        photo.position = end
        photo.bounds = CGRect(origin: .zero, size: ClotheslineLayout.photoSize)
        root.layer?.addSublayer(photo)

        let path = CGMutablePath()
        path.move(to: start)
        path.addQuadCurve(to: end, control: control)
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = path
        move.calculationMode = .paced

        let size = CABasicAnimation(keyPath: "bounds.size")
        size.fromValue = NSValue(size: from.size)
        size.toValue = NSValue(size: ClotheslineLayout.photoSize)

        let tilt = CABasicAnimation(keyPath: "transform.rotation.z")
        tilt.fromValue = 0
        tilt.toValue = tiltDegrees * .pi / 180

        let group = CAAnimationGroup()
        group.animations = [move, size, tilt]
        group.duration = Self.duration
        group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        group.isRemovedOnCompletion = false
        group.fillMode = .forwards
        photo.add(group, forKey: "flight")
    }

    /// Shows the flight and calls `completion` when it has landed.
    func fly(completion: @escaping () -> Void) {
        self.completion = completion
        window.orderFrontRegardless()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(Self.duration * 1000) + 30))
            self?.land()
        }
    }

    private func land() {
        window.orderOut(nil)
        let done = completion
        completion = nil
        done?()
    }
}
