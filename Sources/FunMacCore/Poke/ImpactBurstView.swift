import SwiftUI

struct ImpactBurstView: View {
    private static let pop = Spring(duration: 0.24, bounce: 0.4)

    let burst: ImpactBurst
    let pointerSize: CGFloat
    let now: ContinuousClock.Instant

    var body: some View {
        let size = pointerSize * (burst.level == .big ? 1.65 : 0.9)
        let age = max(0, (now - burst.createdAt) / .seconds(1))
        let lifetime = ImpactBurst.lifetime / .seconds(1)
        let fadeStart = 0.14
        let opacity = min(1, max(0, (lifetime - age) / (lifetime - fadeStart)))
        let scale = Self.pop.value(fromValue: 0.2, toValue: 1, initialVelocity: 0, time: age)

        ZStack {
            ImpactRays()
                .stroke(.white, style: StrokeStyle(lineWidth: size * 0.075, lineCap: .round))
            ImpactRays()
                .stroke(.black, style: StrokeStyle(lineWidth: size * 0.038, lineCap: .round))
            ImpactStar()
                .fill(LinearGradient(
                    colors: [Color(red: 1, green: 0.98, blue: 0.77), Color(red: 1, green: 0.78, blue: 0.14)],
                    startPoint: .top, endPoint: .bottom
                ))
            ImpactStar()
                .stroke(.black, style: StrokeStyle(lineWidth: size * 0.045, lineJoin: .round))

            if let word = burst.word {
                Text(word)
                    .font(.system(size: size * 0.17, weight: .black, design: .rounded))
                    .italic()
                    .foregroundStyle(.black)
                    .rotationEffect(.degrees(-8))
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(scale)
        .compositingGroup()
        .opacity(opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ImpactStar: Shape {
    func path(in rect: CGRect) -> Path {
        let points: [(CGFloat, CGFloat)] = [
            (0.07, 0.50), (0.22, 0.40), (0.14, 0.23), (0.32, 0.29),
            (0.38, 0.10), (0.51, 0.25), (0.66, 0.08), (0.67, 0.28),
            (0.87, 0.18), (0.81, 0.38), (0.95, 0.43), (0.81, 0.53),
            (0.91, 0.69), (0.72, 0.66), (0.72, 0.87), (0.56, 0.74),
            (0.44, 0.92), (0.38, 0.74), (0.20, 0.80), (0.27, 0.61),
        ]
        return Path { path in
            path.addLines(points.map { point($0, in: rect) })
            path.closeSubpath()
        }
    }
}

private struct ImpactRays: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: point((0.13, 0.34), in: rect))
            path.addLine(to: point((0.01, 0.28), in: rect))
            path.move(to: point((0.23, 0.16), in: rect))
            path.addLine(to: point((0.19, 0.03), in: rect))
            path.move(to: point((0.93, 0.28), in: rect))
            path.addLine(to: point((1.01, 0.20), in: rect))
            path.move(to: point((0.84, 0.81), in: rect))
            path.addLine(to: point((0.93, 0.94), in: rect))
            path.move(to: point((0.16, 0.71), in: rect))
            path.addLine(to: point((0.04, 0.79), in: rect))
        }
    }
}

private func point(_ unit: (CGFloat, CGFloat), in rect: CGRect) -> CGPoint {
    CGPoint(x: rect.minX + unit.0 * rect.width, y: rect.minY + unit.1 * rect.height)
}
