import AppKit
import SwiftUI

/// The two sectors that appear across the bottom half of the screen after a hard
/// shake during a drag: the left one deletes the screenshot (to the Trash), the
/// right one archives it. Drops are read from the pointer, so the panel never takes
/// mouse input and never blocks a drop into another app.
enum ClotheslineSector: String, CaseIterable, Sendable {
    case dustbin
    case box

    var title: String {
        switch self {
        case .dustbin: "Delete"
        case .box: "Archive"
        }
    }

    var landedWord: String {
        switch self {
        case .dustbin: "Deleted"
        case .box: "Archived"
        }
    }

    var symbol: String {
        switch self {
        case .dustbin: "trash.fill"
        case .box: "archivebox.fill"
        }
    }
}

@MainActor
final class SectorsModel: ObservableObject {
    @Published var hovered: ClotheslineSector?
    @Published var landed: ClotheslineSector?
    @Published var landings = 0
}

@MainActor
final class ClotheslineSectorsController {
    let model = SectorsModel()
    private var panel: NSPanel?
    private(set) var isShowing = false
    private var frameOnScreen = CGRect.zero

    /// The bottom half of `screen`, where the two sectors sit side by side.
    static func frame(on screen: NSScreen) -> NSRect {
        NSRect(x: screen.frame.minX, y: screen.frame.minY, width: screen.frame.width, height: screen.frame.height / 2)
    }

    /// The sector under `point` (screen coordinates), or nil above the bottom half.
    func sector(at point: CGPoint) -> ClotheslineSector? {
        guard isShowing, frameOnScreen.contains(point) else { return nil }
        return point.x < frameOnScreen.midX ? .dustbin : .box
    }

    /// The centre of a sector, in screen coordinates.
    func center(of sector: ClotheslineSector) -> CGPoint {
        let x = frameOnScreen.minX + frameOnScreen.width * (sector == .dustbin ? 0.25 : 0.75)
        return CGPoint(x: x, y: frameOnScreen.midY)
    }

    func show(on screen: NSScreen) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let target = Self.frame(on: screen)
        frameOnScreen = target
        panel.setFrame(target, display: true)
        if !isShowing {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                panel.animator().alphaValue = 1
            }
        }
        isShowing = true
    }

    func hide() {
        guard isShowing else { return }
        isShowing = false
        model.hovered = nil
        let panel = self.panel
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            panel?.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in panel?.orderOut(nil) }
        })
    }

    /// Removes the sectors at once, with no fade, so nothing lingers after a drop.
    func hideNow() {
        isShowing = false
        model.hovered = nil
        model.landed = nil
        panel?.alphaValue = 0
        panel?.orderOut(nil)
    }

    func setHovered(_ sector: ClotheslineSector?) {
        if model.hovered != sector { model.hovered = sector }
    }

    /// Shows the word for a finished action in the sector, then clears it.
    func landed(_ sector: ClotheslineSector) {
        model.landed = sector
        model.landings += 1
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            self?.model.landed = nil
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.contentView = NSHostingView(rootView: ClotheslineSectorsView(model: model))
        return panel
    }
}

private struct ClotheslineSectorsView: View {
    @ObservedObject var model: SectorsModel

    var body: some View {
        HStack(spacing: 0) {
            SectorCard(sector: .dustbin, model: model)
            SectorCard(sector: .box, model: model)
        }
    }
}

private struct SectorCard: View {
    let sector: ClotheslineSector
    @ObservedObject var model: SectorsModel

    private var hovered: Bool { model.hovered == sector }
    private var tint: Color { sector == .dustbin ? .red : .blue }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 36, style: .continuous)
                .fill(tint.opacity(hovered ? 0.55 : 0.16))
                .overlay(
                    RoundedRectangle(cornerRadius: 36, style: .continuous)
                        .stroke(tint.opacity(hovered ? 0.9 : 0.35), lineWidth: hovered ? 3 : 1)
                )
                .padding(18)

            VStack(spacing: 10) {
                Image(systemName: sector.symbol)
                    .font(.system(size: hovered ? 84 : 64, weight: .medium))
                    .symbolEffect(.bounce, value: model.landings)
                Text(hovered ? "Drop to \(sector.title.lowercased())" : sector.title)
                    .font(.title3.weight(.semibold))
            }
            .foregroundStyle(.primary)

            if model.landed == sector {
                Text(sector.landedWord)
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(tint)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .scaleEffect(hovered ? 1.04 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.72), value: hovered)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: model.landed)
    }
}
