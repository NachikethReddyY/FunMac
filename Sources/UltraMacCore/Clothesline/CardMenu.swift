import AppKit
import SwiftUI

/// What a card's menu offers.
enum CardMenuItem: CaseIterable {
    case openInEditor
    case copy
    case showInFinder
    case archive
    case delete

    var title: String {
        switch self {
        case .openInEditor: "Open in Editor"
        case .copy: "Copy"
        case .showInFinder: "Show in Finder"
        case .archive: "Archive"
        case .delete: "Move to Trash"
        }
    }

    var symbol: String {
        switch self {
        case .openInEditor: "pencil.tip.crop.circle"
        case .copy: "doc.on.doc"
        case .showInFinder: "folder"
        case .archive: "archivebox"
        case .delete: "trash"
        }
    }
}

/// The small menu that opens beside a card when it is clicked. It springs in
/// from the card and closes when the user clicks anywhere else.
@MainActor
final class CardMenuController {
    static let size = CGSize(width: 190, height: 5 * 38 + 14)

    var onAction: ((CardMenuItem) -> Void)?
    private var panel: NSPanel?

    var frame: CGRect? { panel?.frame }

    /// Opens the menu below `card` (screen coordinates), or above it when the
    /// screen has no room below.
    func show(near card: CGRect, on screen: NSScreen) {
        close()
        let area = screen.visibleFrame
        var origin = CGPoint(x: card.midX - Self.size.width / 2, y: card.minY - Self.size.height - 10)
        if origin.y < area.minY { origin.y = card.maxY + 10 }
        origin.x = min(max(origin.x, area.minX + 8), area.maxX - Self.size.width - 8)

        let panel = NSPanel(
            contentRect: NSRect(origin: origin, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: CardMenuView { [weak self] item in
            self?.onAction?(item)
            self?.close()
        })
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        self.panel = panel
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct CardMenuView: View {
    let onPick: (CardMenuItem) -> Void
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 2) {
            ForEach(CardMenuItem.allCases, id: \.self) { item in
                CardMenuRow(item: item) { onPick(item) }
            }
        }
        .padding(7)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.25), radius: 14, y: 8)
        .scaleEffect(appeared ? 1 : 0.9, anchor: .top)
        .opacity(appeared ? 1 : 0)
        .onAppear {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) { appeared = true }
        }
    }
}

private struct CardMenuRow: View {
    let item: CardMenuItem
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label(item.title, systemImage: item.symbol)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(hovering ? Color.primary.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
