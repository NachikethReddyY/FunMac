// Look copied from Tendedero (https://github.com/alejandrobujan/tendedero),
// MIT License, Copyright (c) 2026 Alejandro Buján: the rope, the glass frame,
// the clothespin, and the card shadows. See THIRD_PARTY_NOTICES.md.

import AppKit
import SwiftUI

/// The line: a sagging rope across the top of the screen, a metal clothespin
/// clipped to it for each card, and the card hanging from the pin.
struct ClotheslineView: View {
    @ObservedObject var model: ClotheslineModel
    /// Called when a card is clicked, so its menu can open.
    var onSelect: (UUID) -> Void = { _ in }
    /// Called when a card starts to be dragged, so the piles can open.
    var onDragBegan: (LineQueue.Entry) -> Void = { _ in }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                Rope(width: width)

                if model.displayed.isEmpty {
                    Label("Nothing on the line yet. Take a screenshot and watch it hang!", systemImage: "party.popper")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .position(x: width / 2, y: 80)
                }

                ForEach(Array(model.displayed.enumerated()), id: \.element.id) { index, entry in
                    let fading = model.leaving.contains { $0.id == entry.id }
                    let pinX = ClotheslineLayout.pinX(index: index)
                    let pinY = ClotheslineLayout.ropeY(x: pinX, width: width) + ClotheslineLayout.pinDrop
                    let thumb = model.thumbnails[entry.id]
                    let photo = ClotheslineCard.photoSize(for: thumb?.size ?? ClotheslineLayout.photoSize)
                    let cardHeight = photo.height + 2 * ClotheslineLayout.frameInset

                    ClothesPin(pinned: false)
                        .position(x: pinX, y: pinY)
                        .zIndex(2)
                        .opacity(fading || model.flying.contains(entry.id) ? 0 : 1)

                    ClotheslineCard(
                        entry: entry,
                        image: thumb,
                        gust: model.gust,
                        onSelect: { onSelect(entry.id) },
                        onDragBegan: { onDragBegan(entry) }
                    )
                    .position(x: pinX, y: pinY + 13 + cardHeight / 2)
                    .zIndex(1)
                    .opacity(fading || model.flying.contains(entry.id) ? 0 : (model.dragging.contains(entry.id) ? 0.4 : 1))
                    .scaleEffect(fading ? 0.8 : 1, anchor: .top)
                    .transition(.opacity.combined(with: .scale(scale: 0.7, anchor: .top)))
                }
            }
            .frame(width: width, height: proxy.size.height, alignment: .topLeading)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.72), value: model.displayed.map(\.id))
        .animation(.easeOut(duration: 0.45), value: model.leaving.map(\.id))
        .animation(.easeOut(duration: 0.2), value: model.flying)
        .animation(.easeOut(duration: 0.2), value: model.dragging)
    }
}

/// One photo in its glass frame, hanging from its clothespin.
private struct ClotheslineCard: View {
    let entry: LineQueue.Entry
    let image: NSImage?
    let gust: Int
    let onSelect: () -> Void
    let onDragBegan: () -> Void

    /// Every card hangs a little crooked and swings on a spring.
    @State private var rest = Double.random(in: -2.5...2.5)
    @State private var swing: Double = 0
    @State private var hovering = false

    /// The photo keeps its proportions inside Tendedero's 136 x 104 area, so
    /// the frame hugs it whether the screenshot is wide or tall.
    static func photoSize(for size: CGSize) -> CGSize {
        let maxW = ClotheslineLayout.photoSize.width, maxH = ClotheslineLayout.photoSize.height
        guard size.width > 0, size.height > 0 else { return ClotheslineLayout.photoSize }
        let scale = min(maxW / size.width, maxH / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    var body: some View {
        let photo = Self.photoSize(for: image?.size ?? ClotheslineLayout.photoSize)
        content(photo)
            .rotationEffect(.degrees(rest + swing), anchor: .top)
            .scaleEffect(hovering ? 1.035 : 1, anchor: .top)
            .shadow(color: .black.opacity(hovering ? 0.26 : 0.18), radius: hovering ? 14 : 10, y: hovering ? 8 : 5)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: hovering)
            .onHover { hovering = $0 }
            .onAppear {
                // A card dropped onto the line starts swung and settles like a real one.
                swing = Double.random(in: -9...9)
                withAnimation(.interpolatingSpring(stiffness: 46, damping: 2.6)) { swing = 0 }
            }
            .onChange(of: gust) { _, _ in
                swing = Double.random(in: -6...6)
                withAnimation(.interpolatingSpring(stiffness: 38, damping: 2.4)) { swing = 0 }
            }
            .onTapGesture(perform: onSelect)
            .onDrag({
                onDragBegan()
                return NSItemProvider(object: entry.url as NSURL)
            }, preview: {
                content(photo)
            })
    }

    /// The photo inside its glass frame, with Tendedero's concentric corners.
    private func content(_ photo: CGSize) -> some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
            } else {
                Color.gray.opacity(0.3)
            }
        }
        .frame(width: photo.width, height: photo.height)
        .clipShape(RoundedRectangle(cornerRadius: 16 - ClotheslineLayout.frameInset, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16 - ClotheslineLayout.frameInset, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
        )
        .padding(ClotheslineLayout.frameInset)
        .glassFrame(cornerRadius: 16)
    }
}

/// A crisp glass: the system's blurred material with a thin specular edge
/// lit from above. Copied from Tendedero.
extension View {
    func glassFrame(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return background(.ultraThinMaterial, in: shape)
            .overlay(
                shape.stroke(
                    LinearGradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0.12)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75)
            )
            .overlay(shape.stroke(Color.black.opacity(0.10), lineWidth: 0.5).padding(-0.5))
    }
}

/// A minimal aluminium clip: brushed metal with a slot where it grips the line.
/// Silver for what comes and goes, space grey for what you pinned. Copied from Tendedero.
struct ClothesPin: View {
    var pinned = false

    private let metal = LinearGradient(
        stops: [
            .init(color: Color(white: 0.70), location: 0),
            .init(color: Color(white: 0.93), location: 0.35),
            .init(color: Color(white: 0.82), location: 0.65),
            .init(color: Color(white: 0.62), location: 1),
        ],
        startPoint: .leading, endPoint: .trailing)

    private let spaceGrey = LinearGradient(
        stops: [
            .init(color: Color(white: 0.30), location: 0),
            .init(color: Color(white: 0.47), location: 0.35),
            .init(color: Color(white: 0.38), location: 0.65),
            .init(color: Color(white: 0.24), location: 1),
        ],
        startPoint: .leading, endPoint: .trailing)

    var body: some View {
        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
            .fill(pinned ? spaceGrey : metal)
            .frame(width: 9, height: 26)
            .overlay(
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .stroke(LinearGradient(colors: [Color.white.opacity(pinned ? 0.45 : 0.9), Color.black.opacity(0.18)],
                                           startPoint: .top, endPoint: .bottom),
                            lineWidth: 0.6)
            )
            .overlay(alignment: .top) {
                Capsule()
                    .fill(Color.black.opacity(pinned ? 0.55 : 0.32))
                    .frame(width: 5, height: 1.4)
                    .padding(.top, 8.5)
            }
            .shadow(color: .black.opacity(0.30), radius: 2, y: 1.5)
            .allowsHitTesting(false)
    }
}

/// The rope: a quadratic curve across the screen, drawn in three layers with
/// its ends faded out. Copied from Tendedero's rope.
struct Rope: View {
    let width: CGFloat

    private var path: Path {
        Path { p in
            let top = ClotheslineLayout.ropeTop
            p.move(to: CGPoint(x: -20, y: top))
            p.addQuadCurve(
                to: CGPoint(x: width + 20, y: top),
                control: CGPoint(x: width / 2, y: top + 2 * ClotheslineLayout.sag(width: width)))
        }
    }

    var body: some View {
        ZStack {
            path.stroke(Color.black.opacity(0.22), lineWidth: 1.4).offset(y: 1.2).blur(radius: 1.2)
            path.stroke(Color(white: 0.55), lineWidth: 1.2)
            path.stroke(Color.white.opacity(0.45), lineWidth: 0.4).offset(y: -0.35)
        }
        .mask(
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.08),
                .init(color: .black, location: 0.92),
                .init(color: .clear, location: 1),
            ], startPoint: .leading, endPoint: .trailing)
        )
        .allowsHitTesting(false)
    }
}
