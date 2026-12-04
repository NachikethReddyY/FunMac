import SwiftUI

/// An original cartoon white-glove pointing hand with a ribbed cuff and a
/// long arm that fades out. Redrawn from scratch as vector paths (no image
/// files), in the classic "pointing glove" style.
///
/// Design space: the hand is drawn pointing straight up in a ~64 x 76 box
/// with the fingertip at `tip`; the arm continues below the cuff. The whole
/// drawing is then tilted so the finger points up and to the left.
public struct GloveHandView: View {
    public static let tip = CGPoint(x: 27.5, y: 2.5)
    public static let handSize = CGSize(width: 64, height: 76)
    public static let armLength: CGFloat = 700
    public static let tiltDegrees: Double = -32
    public static let designSize = CGSize(width: 64, height: 76 + armLength)

    /// Reference drawing coordinates are 0.3 x design units.
    private static let u: CGFloat = 0.3
    private static let lineWidth: CGFloat = 3

    public init() {}

    public var body: some View {
        ZStack(alignment: .topLeading) {
            arm
            cuff
            glove
        }
        .frame(width: Self.designSize.width, height: Self.designSize.height, alignment: .topLeading)
        .rotationEffect(
            .degrees(Self.tiltDegrees),
            anchor: UnitPoint(x: Self.tip.x / Self.designSize.width, y: Self.tip.y / Self.designSize.height)
        )
    }

    private var arm: some View {
        Rectangle()
            .fill(LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom))
            .frame(width: 13, height: Self.armLength)
            .offset(x: 29, y: 73)
    }

    private var cuff: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 2.5)
                .fill(.white)
                .overlay(RoundedRectangle(cornerRadius: 2.5).stroke(.black, lineWidth: Self.lineWidth))
                .frame(width: 28, height: 20)
                .offset(x: 21.6, y: 55.5)
            ForEach(0..<4, id: \.self) { i in
                Capsule().fill(.black)
                    .frame(width: 2, height: 11)
                    .offset(x: 27 + CGFloat(i) * 5.4 - 1, y: 61)
            }
        }
    }

    private var glove: some View {
        ZStack(alignment: .topLeading) {
            Self.silhouette.fill(.white)
            Self.silhouette.stroke(.black, style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round, lineJoin: .round))
            Self.creases.stroke(.black, style: StrokeStyle(lineWidth: Self.lineWidth * 0.8, lineCap: .round, lineJoin: .round))
        }
        .frame(width: Self.designSize.width, height: Self.handSize.height, alignment: .topLeading)
    }

    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * u, y: y * u) }

    /// Finger, thumb and three knuckle bumps as one closed outline.
    static var silhouette: Path {
        Path { s in
            s.move(to: p(72, 32))
            s.addCurve(to: p(110, 32), control1: p(72, 0), control2: p(110, 0))   // fingertip
            s.addLine(to: p(110, 84))
            s.addCurve(to: p(150, 98), control1: p(122, 80), control2: p(142, 82))  // knuckle 1
            s.addCurve(to: p(172, 112), control1: p(160, 90), control2: p(174, 100)) // knuckle 2
            s.addCurve(to: p(186, 140), control1: p(190, 108), control2: p(196, 128)) // knuckle 3
            s.addCurve(to: p(168, 190), control1: p(190, 160), control2: p(180, 178)) // side down
            s.addLine(to: p(76, 190))
            s.addCurve(to: p(56, 150), control1: p(70, 172), control2: p(60, 162))    // heel of palm
            s.addCurve(to: p(22, 120), control1: p(38, 146), control2: p(20, 136))    // thumb underside
            s.addCurve(to: p(40, 100), control1: p(18, 108), control2: p(28, 98))     // thumb tip
            s.addCurve(to: p(72, 76), control1: p(54, 100), control2: p(66, 92))      // thumb top to finger
            s.closeSubpath()
        }
    }

    /// Thumb crease and two small knuckle lines.
    static var creases: Path {
        Path { s in
            s.move(to: p(72, 84))
            s.addCurve(to: p(56, 126), control1: p(70, 106), control2: p(64, 118))
            s.move(to: p(132, 148))
            s.addCurve(to: p(122, 172), control1: p(134, 158), control2: p(128, 166))
        }
    }
}

/// Where the glove's fingertip sits inside its design box, so callers can
/// pin the fingertip on the cursor.
public enum GloveGeometry {
    /// Offset from the box centre to the fingertip, in design units.
    public static var tipFromCenter: CGPoint {
        CGPoint(
            x: GloveHandView.tip.x - GloveHandView.designSize.width / 2,
            y: GloveHandView.tip.y - GloveHandView.designSize.height / 2
        )
    }
}
