import AppKit
import CoreGraphics
import SwiftUI

public enum OverlayLevel {
    case aboveApps
    case belowApps
}

public struct ScreenInfo {
    public let frame: CGRect
    public let scale: CGFloat
    public let index: Int

    public init(frame: CGRect, scale: CGFloat, index: Int) {
        self.frame = frame
        self.scale = scale
        self.index = index
    }
}

@MainActor
public final class OverlayService: OverlayServing {
    private struct Overlay {
        let level: OverlayLevel
        let content: (ScreenInfo) -> AnyView
        var panels: [NSPanel] = []
    }

    private var overlays: [String: Overlay] = [:]
    private let notificationCenter: NotificationCenter
    private var screenChangeObserver: NSObjectProtocol?

    public init(notificationCenter: NotificationCenter = .default) {
        self.notificationCenter = notificationCenter
        screenChangeObserver = notificationCenter.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildAllPanels() }
        }
    }

    isolated deinit {
        if let screenChangeObserver {
            notificationCenter.removeObserver(screenChangeObserver)
        }
    }

    public func show<V: View>(id: String, level: OverlayLevel, @ViewBuilder content: @escaping (ScreenInfo) -> V) {
        removePanels(for: id)
        overlays[id] = Overlay(level: level, content: { AnyView(content($0)) })
        rebuildPanels(for: id)
    }

    public func hide(id: String) {
        removePanels(for: id)
        overlays.removeValue(forKey: id)
    }

    private func rebuildAllPanels() {
        for id in Array(overlays.keys) {
            removePanels(for: id)
            rebuildPanels(for: id)
        }
    }

    private func rebuildPanels(for id: String) {
        guard var overlay = overlays[id] else { return }
        overlay.panels = NSScreen.screens.enumerated().map { index, screen in
            let panel = NSPanel(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.isFloatingPanel = true
            panel.becomesKeyOnlyIfNeeded = true
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = false
            panel.level = overlay.level == .aboveApps
                ? NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
                : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.sharingType = .readOnly
            panel.contentView = NSHostingView(rootView: overlay.content(
                ScreenInfo(frame: screen.frame, scale: screen.backingScaleFactor, index: index)
            ))
            panel.orderFrontRegardless()
            return panel
        }
        overlays[id] = overlay
    }

    private func removePanels(for id: String) {
        guard var overlay = overlays[id] else { return }
        overlay.panels.forEach { $0.orderOut(nil) }
        overlay.panels.removeAll()
        overlays[id] = overlay
    }
}

extension OverlayLevel: Equatable {}
