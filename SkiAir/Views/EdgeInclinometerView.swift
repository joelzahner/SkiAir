import SwiftUI

/// Calm Swiss-minimalist semicircular inclinometer (-70° … 0° … +70°) for live ski boot edging.
struct EdgeInclinometerView: View {
    let signedEdgeDegrees: Double
    let maxLeftDegrees: Double
    let maxRightDegrees: Double
    let isConnected: Bool

    private let maxDisplayAngle: Double = 70.0

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Canvas { context, size in
                    let radius = min(size.width * 0.44, size.height * 0.86)
                    let center = CGPoint(x: size.width / 2.0, y: size.height - 10)
                    let trackColor = Color.secondary.opacity(isConnected ? 0.22 : 0.14)
                    let tickColor = Color.secondary.opacity(isConnected ? 0.35 : 0.18)
                    let accent = isConnected ? Color.accentColor : Color.secondary.opacity(0.35)

                    // Base semicircle arc: -70° (left) to +70° (right) mapped around top (-90°).
                    let startAngle = Angle.degrees(-90.0 - maxDisplayAngle)
                    let endAngle = Angle.degrees(-90.0 + maxDisplayAngle)

                    var baseArc = Path()
                    baseArc.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
                    context.stroke(baseArc, with: .color(trackColor), style: StrokeStyle(lineWidth: 3.0, lineCap: .round))

                    // Hairline ticks every 15° (-60, -45, -30, -15, 0, 15, 30, 45, 60)
                    for deg in stride(from: -60, through: 60, by: 15) {
                        let rad = (Double(deg) - 90.0) * .pi / 180.0
                        let isMajor = deg == 0 || abs(deg) == 45
                        let innerR = radius - (isMajor ? 10 : 6)
                        let outerR = radius + (isMajor ? 4 : 0)
                        var tick = Path()
                        tick.move(to: CGPoint(x: center.x + cos(rad) * innerR, y: center.y + sin(rad) * innerR))
                        tick.addLine(to: CGPoint(x: center.x + cos(rad) * outerR, y: center.y + sin(rad) * outerR))
                        context.stroke(tick, with: .color(tickColor), lineWidth: isMajor ? 1.5 : 0.9)
                    }

                    // Subtle session max markers for Left & Right
                    if maxLeftDegrees > 2 {
                        let clamped = min(maxDisplayAngle, maxLeftDegrees)
                        let rad = (-90.0 - clamped) * .pi / 180.0
                        let pt = CGPoint(x: center.x + cos(rad) * radius, y: center.y + sin(rad) * radius)
                        context.fill(
                            Path(ellipseIn: CGRect(x: pt.x - 3.5, y: pt.y - 3.5, width: 7, height: 7)),
                            with: .color(accent.opacity(0.45))
                        )
                    }
                    if maxRightDegrees > 2 {
                        let clamped = min(maxDisplayAngle, maxRightDegrees)
                        let rad = (-90.0 + clamped) * .pi / 180.0
                        let pt = CGPoint(x: center.x + cos(rad) * radius, y: center.y + sin(rad) * radius)
                        context.fill(
                            Path(ellipseIn: CGRect(x: pt.x - 3.5, y: pt.y - 3.5, width: 7, height: 7)),
                            with: .color(accent.opacity(0.45))
                        )
                    }

                    // Active edging arc from 0° to current clamped angle
                    if isConnected && abs(signedEdgeDegrees) > 0.5 {
                        let clamped = max(-maxDisplayAngle, min(maxDisplayAngle, signedEdgeDegrees))
                        var activeArc = Path()
                        activeArc.addArc(
                            center: center,
                            radius: radius,
                            startAngle: .degrees(-90.0),
                            endAngle: .degrees(-90.0 + clamped),
                            clockwise: clamped < 0
                        )
                        context.stroke(activeArc, with: .color(accent), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))

                        let dotRad = (-90.0 + clamped) * .pi / 180.0
                        let dotPt = CGPoint(x: center.x + cos(dotRad) * radius, y: center.y + sin(dotRad) * radius)
                        context.fill(
                            Path(ellipseIn: CGRect(x: dotPt.x - 6, y: dotPt.y - 6, width: 12, height: 12)),
                            with: .color(accent)
                        )
                    }
                }
                .frame(height: 118)

                VStack(spacing: 2) {
                    Text(String(format: "%.0f°", abs(signedEdgeDegrees)))
                        .font(.system(size: 40, weight: .semibold, design: .default).monospacedDigit())
                        .foregroundStyle(isConnected ? .primary : .tertiary)

                    Text(directionLabel)
                        .font(.caption2.weight(.semibold))
                        .tracking(1.1)
                        .foregroundStyle(isConnected && abs(signedEdgeDegrees) >= 3 ? .secondary : .tertiary)
                }
                .offset(y: 22)
            }

            HStack {
                Text("70° L")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                Spacer()
                Text("0°")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                Spacer()
                Text("70° R")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 18)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Aktuelle Schräglage")
        .accessibilityValue(isConnected ? "\(Int(abs(signedEdgeDegrees).rounded())) Grad \(directionLabel)" : "Nicht verbunden")
    }

    private var directionLabel: String {
        guard isConnected else { return "OFFLINE" }
        if signedEdgeDegrees < -3 {
            return "LINKS"
        } else if signedEdgeDegrees > 3 {
            return "RECHTS"
        } else {
            return "NEUTRAL"
        }
    }
}
