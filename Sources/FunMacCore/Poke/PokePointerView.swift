import AppKit
import SwiftUI

public struct PokePointerView: View {
    private let state: PokeState
    private let screen: ScreenInfo
    private let settings: PokeSettings

    public init(state: PokeState, screen: ScreenInfo, settings: PokeSettings) {
        self.state = state
        self.screen = screen
        self.settings = settings
    }

    public var body: some View {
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
                    Image(systemName: symbol)
                        .font(.system(size: settings.size, weight: .regular))
                        .foregroundStyle(pointerColor)
                        .rotationEffect(.degrees(state.tapCount.isMultiple(of: 2) ? 0 : angle))
                        .scaleEffect(state.tapCount.isMultiple(of: 2) ? 1 : scale)
                }
                .animation(.spring(duration: 0.12), value: state.tapCount)
                .position(x: localPosition.x, y: screen.frame.height - localPosition.y)
            }
        }
        .frame(width: screen.frame.width, height: screen.frame.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private var symbol: String {
        switch settings.style {
        case .hand: "hand.point.up.left.fill"
        case .paw: "pawprint.fill"
        case .arrow: "cursorarrow"
        }
    }

    private var pointerColor: Color {
        let hex = settings.colorHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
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
