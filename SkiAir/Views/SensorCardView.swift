import SwiftUI

struct SensorCard<Content: View>: View {
    let title: String
    var trailingText: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if let trailingText {
                    Text(trailingText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }

            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.75)
        )
    }
}

struct AxisRowView: View {
    let label: String
    let value: Double
    let referenceRange: Double
    var decimals: Int = 2
    var unitSuffix: String = ""
    var labelWidth: CGFloat = 68
    var isDimmed: Bool = false

    private var sanitizedValue: Double {
        let epsilon = pow(10.0, Double(-decimals)) * 0.5
        return abs(value) < epsilon ? 0.0 : value
    }

    private var formattedValue: String {
        let number = String(format: "%+.\(decimals)f", sanitizedValue)
        return unitSuffix.isEmpty ? number : "\(number)\(unitSuffix)"
    }

    private var normalizedValue: Double {
        guard referenceRange > 0 else { return 0 }
        return max(-1.0, min(1.0, sanitizedValue / referenceRange))
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(isDimmed ? .tertiary : .secondary)
                .frame(width: labelWidth, alignment: .leading)
                .lineLimit(1)

            GeometryReader { geometry in
                let width = geometry.size.width
                let centerX = width / 2.0
                let barWidth = abs(normalizedValue) * centerX
                let barX = normalizedValue >= 0 ? centerX : centerX - barWidth

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.14))
                        .frame(height: 3)

                    if !isDimmed && barWidth > 0.5 {
                        Capsule()
                            .fill(Color.accentColor)
                            .frame(width: barWidth, height: 3)
                            .offset(x: barX)
                    }

                    Rectangle()
                        .fill(Color.secondary.opacity(0.35))
                        .frame(width: 1, height: 7)
                        .offset(x: centerX - 0.5)
                }
                .frame(height: geometry.size.height)
            }
            .frame(height: 12)

            Text(formattedValue)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(isDimmed ? .tertiary : .primary)
                .frame(width: 82, alignment: .trailing)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}
