import AppKit
import SwiftUI

public struct PokePointerView: View {
    private let state: PokeState
    private let screen: ScreenInfo
    private let currentSettings: () -> PokeSettings

    public init(state: PokeState, screen: ScreenInfo, settings: PokeSettings) {
        self.init(state: state, screen: screen, settings: { settings })
    }

    init(state: PokeState, screen: ScreenInfo, settings: @escaping () -> PokeSettings) {
        self.state = state
        self.screen = screen
        self.currentSettings = settings
    }

    public var body: some View {
        let settings = currentSettings()
        let pointerColor = Self.pointerColor(hex: settings.colorHex)
        let visible = screen.frame.contains(state.position)
        let localPosition = OverlayGeometry.localPoint(global: state.position, screenFrame: screen.frame)
        let boostScale = 1 + min(max(state.intensity, 0), 0.5)
        let scale = MoodCurve.tapScale(mood: settings.mood) * boostScale
        let angle = MoodCurve.tapAngle(mood: settings.mood)

        ZStack(alignment: .topLeading) {
            if visible {
                ZStack {
                    if settings.flashes {
                        Circle()
                            .stroke(pointerColor.opacity(0.65), lineWidth: 2)
                            .frame(width: settings.size * MoodCurve.ringRadius(mood: settings.mood),
                                   height: settings.size * MoodCurve.ringRadius(mood: settings.mood))
                            .scaleEffect(state.tapCount.isMultiple(of: 2) ? 0.35 : 1)
                            .opacity(state.tapCount == 0 ? 0 : 0.75)
                    }
                    if settings.style == .glove {
                        gloveHand(settings: settings, scale: scale, angle: angle)
                    } else {
                        Image(systemName: settings.style.symbolName)
                            .font(.system(size: settings.size, weight: .regular))
                            .foregroundStyle(pointerColor)
                            .shadow(color: .black.opacity(0.9), radius: 0, x: 1.5, y: 1.5)
                            .shadow(color: .black.opacity(0.9), radius: 0, x: -1.5, y: -1.5)
                            .shadow(color: .black.opacity(0.5), radius: 4)
                            .rotationEffect(.degrees(state.tapCount.isMultiple(of: 2) ? 0 : angle))
                            .scaleEffect(state.tapCount.isMultiple(of: 2) ? 1 : scale)
                    }
                }
                .animation(.spring(duration: 0.12), value: state.tapCount)
                .position(x: localPosition.x + tipOffset(settings), y: screen.frame.height - localPosition.y + tipOffset(settings))
            }
        }
        .frame(width: screen.frame.width, height: screen.frame.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    /// Glove drawn so its fingertip stays pinned on the cursor hotspot while
    /// it tilts and scales on each tap.
    private func gloveHand(settings: PokeSettings, scale: Double, angle: Double) -> some View {
        let k = settings.size / GloveHandView.handSize.width
        let tapped = !state.tapCount.isMultiple(of: 2)
        let tip = GloveGeometry.tipFromCenter
        return GloveHandView()
            .scaleEffect(k * (tapped ? scale : 1), anchor: UnitPoint(
                x: GloveHandView.tip.x / GloveHandView.designSize.width,
                y: GloveHandView.tip.y / GloveHandView.designSize.height))
            .rotationEffect(.degrees(tapped ? angle * 0.5 : 0), anchor: UnitPoint(
                x: GloveHandView.tip.x / GloveHandView.designSize.width,
                y: GloveHandView.tip.y / GloveHandView.designSize.height))
            .offset(x: -tip.x, y: -tip.y)
    }

    /// Shifts the glyph so its fingertip/arrow tip sits on the real cursor hotspot.
    private func tipOffset(_ settings: PokeSettings) -> CGFloat {
        (settings.style == .paw || settings.style == .glove) ? 0 : settings.size * 0.4
    }

    private static func pointerColor(hex: String) -> Color {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard let value = UInt64(hex, radix: 16) else { return .white }
        let red, green, blue: Double
        if hex.count == 6 {
            red = Double((value >> 16) & 0xFF) / 255
            green = Double((value >> 8) & 0xFF) / 255
            blue = Double(value & 0xFF) / 255
        } else if hex.count == 8 {
            red = Double((value >> 24) & 0xFF) / 255
            green = Double((value >> 16) & 0xFF) / 255
            blue = Double((value >> 8) & 0xFF) / 255
        } else { return .white }
        return Color(.sRGB, red: red, green: green, blue: blue, opacity: 1)
    }
}
