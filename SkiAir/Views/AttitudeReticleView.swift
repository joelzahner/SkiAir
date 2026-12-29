import SwiftUI

struct AttitudeReticleView: View {
    let pitchDegrees: Double
    let rollDegrees: Double
    let yawDegrees: Double
    let isConnected: Bool

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
            let outerRadius: CGFloat = min(size.width, size.height) * 0.43
            let innerRadius: CGFloat = outerRadius * 0.52
            let maxDotTravel: CGFloat = outerRadius - 10.0

            let ringColor = Color.secondary.opacity(isConnected ? 0.28 : 0.16)
            let innerRingColor = Color.secondary.opacity(isConnected ? 0.18 : 0.10)
            let crossColor = Color.secondary.opacity(isConnected ? 0.20 : 0.10)
            let accent = isConnected ? Color.accentColor : Color.secondary.opacity(0.35)

            // Outer hairline ring
            let outerRect = CGRect(
                x: center.x - outerRadius,
                y: center.y - outerRadius,
                width: outerRadius * 2,
                height: outerRadius * 2
            )
            context.stroke(Path(ellipseIn: outerRect), with: .color(ringColor), lineWidth: 1.0)

            // Inner reference ring
            let innerRect = CGRect(
                x: center.x - innerRadius,
                y: center.y - innerRadius,
                width: innerRadius * 2,
                height: innerRadius * 2
            )
            context.stroke(Path(ellipseIn: innerRect), with: .color(innerRingColor), lineWidth: 0.75)

            // Delicate crosshair
            var crossPath = Path()
            let gap: CGFloat = 6
            crossPath.move(to: CGPoint(x: center.x - outerRadius, y: center.y))
            crossPath.addLine(to: CGPoint(x: center.x - gap, y: center.y))
            crossPath.move(to: CGPoint(x: center.x + gap, y: center.y))
            crossPath.addLine(to: CGPoint(x: center.x + outerRadius, y: center.y))
            crossPath.move(to: CGPoint(x: center.x, y: center.y - outerRadius))
            crossPath.addLine(to: CGPoint(x: center.x, y: center.y - gap))
            crossPath.move(to: CGPoint(x: center.x, y: center.y + gap))
            crossPath.addLine(to: CGPoint(x: center.x, y: center.y + outerRadius))
            context.stroke(crossPath, with: .color(crossColor), lineWidth: 0.75)

            // Subtle north reference tick
            var tickPath = Path()
            tickPath.move(to: CGPoint(x: center.x, y: center.y - outerRadius - 5))
            tickPath.addLine(to: CGPoint(x: center.x, y: center.y - outerRadius + 3))
            context.stroke(tickPath, with: .color(Color.secondary.opacity(isConnected ? 0.55 : 0.25)), lineWidth: 1.25)

            // Top arc indicating yaw (-180°..+180°)
            if isConnected && abs(yawDegrees) > 0.3 {
                let clampedYaw = max(-180.0, min(180.0, yawDegrees))
                let startAngle = Angle.degrees(-90.0)
                let endAngle = Angle.degrees(-90.0 - clampedYaw)
                var arcPath = Path()
                arcPath.addArc(
                    center: center,
                    radius: outerRadius,
                    startAngle: startAngle,
                    endAngle: endAngle,
                    clockwise: clampedYaw > 0
                )
                context.stroke(
                    arcPath,
                    with: .color(accent.opacity(0.9)),
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                )
            }

            // Indicator dot displaced by roll (x) and pitch (y), clamped cleanly inside ring
            let normX = isConnected ? max(-1.0, min(1.0, rollDegrees / 90.0)) : 0.0
            let normY = isConnected ? max(-1.0, min(1.0, pitchDegrees / 90.0)) : 0.0
            var dx = CGFloat(normX) * maxDotTravel
            var dy = CGFloat(-normY) * maxDotTravel
            let distance = hypot(dx, dy)
            if distance > maxDotTravel && distance > 0 {
                let scale = maxDotTravel / distance
                dx *= scale
                dy *= scale
            }

            let dotCenter = CGPoint(x: center.x + dx, y: center.y + dy)
            let haloRadius: CGFloat = 10.0
            let coreRadius: CGFloat = 5.0

            if isConnected {
                context.fill(
                    Path(ellipseIn: CGRect(
                        x: dotCenter.x - haloRadius,
                        y: dotCenter.y - haloRadius,
                        width: haloRadius * 2,
                        height: haloRadius * 2
                    )),
                    with: .color(accent.opacity(0.20))
                )
            }

            context.fill(
                Path(ellipseIn: CGRect(
                    x: dotCenter.x - coreRadius,
                    y: dotCenter.y - coreRadius,
                    width: coreRadius * 2,
                    height: coreRadius * 2
                )),
                with: .color(accent)
            )
        }
        .frame(width: 156, height: 156)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ausrichtung")
        .accessibilityValue(
            isConnected
                ? String(format: "Nicken %.0f Grad, Neigen %.0f Grad, Drehen %.0f Grad", pitchDegrees, rollDegrees, yawDegrees)
                : "Nicht verbunden"
        )
    }
}
