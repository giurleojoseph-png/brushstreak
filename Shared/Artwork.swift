import SwiftUI

/// A molar. Drawn in a unit square and scaled to fit.
struct ToothShape: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let origin = CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: origin.x + x * side, y: origin.y + y * side) }
        var path = Path()
        path.move(to: p(0.50, 0.15))
        path.addCurve(to: p(0.15, 0.10), control1: p(0.40, 0.06), control2: p(0.25, 0.02))
        path.addCurve(to: p(0.11, 0.53), control1: p(0.03, 0.20), control2: p(0.03, 0.38))
        path.addCurve(to: p(0.30, 0.98), control1: p(0.18, 0.67), control2: p(0.17, 0.97))
        path.addCurve(to: p(0.50, 0.68), control1: p(0.41, 0.99), control2: p(0.38, 0.68))
        path.addCurve(to: p(0.70, 0.98), control1: p(0.62, 0.68), control2: p(0.59, 0.99))
        path.addCurve(to: p(0.89, 0.53), control1: p(0.83, 0.97), control2: p(0.82, 0.67))
        path.addCurve(to: p(0.85, 0.10), control1: p(0.97, 0.38), control2: p(0.97, 0.20))
        path.addCurve(to: p(0.50, 0.15), control1: p(0.75, 0.02), control2: p(0.60, 0.06))
        path.closeSubpath()
        return path
    }
}

/// A toothbrush lying at 45 degrees, bristles up.
struct ToothbrushShape: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        var path = Path()
        path.addRoundedRect(in: CGRect(x: 0.00, y: 0.50, width: 0.56, height: 0.14), cornerSize: CGSize(width: 0.07, height: 0.07))
        path.addRoundedRect(in: CGRect(x: 0.48, y: 0.535, width: 0.30, height: 0.07), cornerSize: CGSize(width: 0.035, height: 0.035))
        path.addRoundedRect(in: CGRect(x: 0.68, y: 0.50, width: 0.32, height: 0.14), cornerSize: CGSize(width: 0.06, height: 0.06))
        for index in 0..<4 {
            path.addRoundedRect(in: CGRect(x: 0.705 + CGFloat(index) * 0.07, y: 0.30, width: 0.05, height: 0.18),
                                cornerSize: CGSize(width: 0.02, height: 0.02))
        }
        let transform = CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .scaledBy(x: side * 1.12, y: side * 1.12)
            .rotated(by: -.pi / 4)
            .translatedBy(x: -0.5, y: -0.5)
        return path.applying(transform)
    }
}

/// A floss pick: handle, bow and a thin string.
struct FlossPick: View {
    var lineWidth: CGFloat = 0.11

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let p = { (x: CGFloat, y: CGFloat) in CGPoint(x: x * side, y: y * side) }
            ZStack {
                Path { path in
                    path.move(to: p(0.08, 0.92))
                    path.addLine(to: p(0.50, 0.50))
                    path.move(to: p(0.50, 0.07))
                    path.addCurve(to: p(0.50, 0.50), control1: p(0.36, 0.20), control2: p(0.36, 0.38))
                    path.addCurve(to: p(0.93, 0.50), control1: p(0.62, 0.64), control2: p(0.80, 0.64))
                }
                .stroke(style: StrokeStyle(lineWidth: side * lineWidth, lineCap: .round, lineJoin: .round))
                Path { path in
                    path.move(to: p(0.50, 0.07))
                    path.addLine(to: p(0.93, 0.50))
                }
                .stroke(style: StrokeStyle(lineWidth: side * lineWidth * 0.4, lineCap: .round))
            }
            .frame(width: side, height: side)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
    }
}

struct TaskIcon: View {
    let task: DentalTask

    var body: some View {
        if task.isBrushing {
            ToothbrushShape()
        } else {
            FlossPick()
        }
    }
}

/// The path the sun or moon takes across a window.
struct SkyArc: Shape {
    /// 0…1, how much of the arc to draw.
    var progress: Double
    var inset: CGFloat = 16

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    static func point(_ progress: Double, in rect: CGRect, inset: CGFloat) -> CGPoint {
        let angle = Double.pi * (1 - min(max(progress, 0), 1))
        return CGPoint(x: rect.midX + (rect.width / 2 - inset) * CGFloat(cos(angle)),
                       y: rect.maxY - (rect.height - inset) * CGFloat(sin(angle)))
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: Self.point(0, in: rect, inset: inset))
        let steps = max(1, Int(progress * 80))
        for step in 1...steps {
            path.addLine(to: Self.point(progress * Double(step) / Double(steps), in: rect, inset: inset))
        }
        return path
    }
}

struct Stars: View {
    var body: some View {
        Canvas { context, size in
            // Fixed positions from a small generator, so the sky never jumps around.
            var seed: UInt64 = 7
            func next() -> CGFloat {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return CGFloat(seed >> 40) / CGFloat(1 << 24)
            }
            for _ in 0..<46 {
                let x = next() * size.width, y = next() * size.height * 0.55
                let radius = 0.5 + next() * 1.1, opacity = 0.25 + Double(next()) * 0.6
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)),
                             with: .color(.white.opacity(opacity)))
            }
        }
        .accessibilityHidden(true)
    }
}

struct SkyBackground: View {
    let routine: Routine

    var body: some View {
        Theme.sky(routine)
            .overlay {
                if routine == .night { Stars() }
            }
    }
}

/// Sun by day, moon by night.
struct SkyMarker: View {
    let routine: Routine
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            Circle()
                .fill(routine == .morning ? Theme.sun : Theme.moon)
                .frame(width: size, height: size)
                .shadow(color: (routine == .morning ? Theme.sun : Theme.moon).opacity(0.9), radius: size * 0.45)
            if routine == .night {
                Circle().fill(Color(hex: 0xD9D2B4)).frame(width: size * 0.24, height: size * 0.24).offset(x: -size * 0.16, y: -size * 0.12)
                Circle().fill(Color(hex: 0xD9D2B4)).frame(width: size * 0.16, height: size * 0.16).offset(x: size * 0.18, y: size * 0.14)
            }
        }
        .accessibilityHidden(true)
    }
}
