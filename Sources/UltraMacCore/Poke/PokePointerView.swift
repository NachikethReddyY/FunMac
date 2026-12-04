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
        let hotspot = viewPoint(for: state.position)
        let glyphOffset = tipOffset(settings)
        let intensity = state.intensity
        let bursts = state.impacts.bursts.filter { screen.frame.contains($0.position) }

        ZStack(alignment: .topLeading) {
            // Keep the animator mounted as the cursor crosses between screens.
            KeyframeAnimator(initialValue: 0.0, trigger: state.tapCount) { amount in
                Self.pointer(settings: settings, color: pointerColor, intensity: intensity, amount: amount)
            } keyframes: { _ in
                CubicKeyframe(1, duration: 0.08, endVelocity: 0)
                CubicKeyframe(-1, duration: 0.06, endVelocity: 0)
                CubicKeyframe(0, duration: 0.12, endVelocity: 0)
            }
            .position(x: hotspot.x + glyphOffset, y: hotspot.y + glyphOffset)
            .opacity(visible ? 1 : 0)
            .zIndex(1) // the hand always draws over the comic bursts

            if settings.flashes && !bursts.isEmpty {
                TimelineView(.animation) { _ in
                    let now = ContinuousClock.now
                    ZStack {
                        ForEach(bursts) { burst in
                            ImpactBurstView(burst: burst, pointerSize: settings.size, now: now)
                                .position(viewPoint(for: burst.position))
                        }
                    }
                }
            }
        }
        .frame(width: screen.frame.width, height: screen.frame.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private static func pointer(
        settings: PokeSettings, color: Color, intensity: Double, amount: Double
    ) -> some View {
        let boost = 1 + min(max(intensity, 0), ClickRateTracker.maxBoost)
        let angleStrength = MoodCurve.tapAngle(mood: settings.mood) / 40 * boost
        let scaleStrength = (MoodCurve.tapScale(mood: settings.mood) - 0.8) * boost
        let pitch = -(amount >= 0 ? 25 : 18) * amount * angleStrength
        let travel = -(amount >= 0 ? 10 : 4) * amount * angleStrength * settings.size / 48
        let scale = 1 + (amount >= 0 ? 0.08 : 0.06) * amount * scaleStrength

        if settings.style == .glove {
            let sizeFactor = settings.size / GloveHandView.handSize.width
            let tip = GloveGeometry.tipFromCenter
            let anchor = UnitPoint(
                x: GloveHandView.tip.x / GloveHandView.designSize.width,
                y: GloveHandView.tip.y / GloveHandView.designSize.height
            )
            GloveHandView()
                .scaleEffect(sizeFactor * scale, anchor: anchor)
                .rotation3DEffect(.degrees(pitch), axis: (x: 1, y: 0, z: 0), anchor: anchor, perspective: 0.45)
                .offset(x: -tip.x, y: -tip.y + travel)
        } else {
            Image(systemName: settings.style.symbolName)
                .font(.system(size: settings.size, weight: .regular))
                .foregroundStyle(color)
                .shadow(color: .black.opacity(0.9), radius: 0, x: 1.5, y: 1.5)
                .shadow(color: .black.opacity(0.9), radius: 0, x: -1.5, y: -1.5)
                .shadow(color: .black.opacity(0.5), radius: 4)
                .rotationEffect(.degrees(-pitch))
                .scaleEffect(scale)
                .offset(y: travel)
        }
    }

    private func viewPoint(for position: CGPoint) -> CGPoint {
        let local = OverlayGeometry.localPoint(global: position, screenFrame: screen.frame)
        return CGPoint(x: local.x, y: screen.frame.height - local.y)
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
