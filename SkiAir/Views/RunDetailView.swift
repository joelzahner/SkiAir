import Charts
import SwiftUI

struct RunDetailView: View {
    let run: SkiRun

    @State private var chartMode: TimelineMetric = .edge
    @State private var showTurns = false

    private enum TimelineMetric: String, CaseIterable, Identifiable {
        case edge = "Schräglage"
        case gForce = "G-Kraft"
        case altitudeSpeed = "Höhe"

        var id: String { rawValue }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                heroGrid
                timelineChartCard
                symmetryCard

                if !run.jumps.isEmpty {
                    jumpsCard
                }

                turnsDisclosureCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Abfahrt #\(run.runNumber)")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var heroGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            kpiCard("Kurven", "\(run.turnCount)", "L \(run.leftTurnCount) · R \(run.rightTurnCount)")
            kpiCard("Max Schräglage", String(format: "%.0f°", run.maxEdgeAngleDeg), String(format: "Ø %.0f°", run.avgPeakEdgeAngleDeg))
            kpiCard("Max G-Kraft", String(format: "%.2f g", run.maxGForce), String(format: "Ø Kurve %.2f g", run.avgTurnGForce))
            kpiCard("Carving-Score", "\(run.carvingScore)", run.chatterLabel)
            kpiCard("Dauer", SkiFormat.duration(run.duration), String(format: "%.1f Kurven/min", run.turnsPerMinute))
            if run.verticalDropMeters >= 10 {
                kpiCard(
                    "Höhenmeter ↓",
                    SkiFormat.vertical(run.verticalDropMeters),
                    run.avgSlopeDegrees.map { String(format: "Ø Gefälle %.0f°", $0) } ?? SkiFormat.meters(run.distanceMeters)
                )
            } else if let maxSpeed = run.maxSpeedKmh {
                kpiCard(
                    "Max Tempo",
                    String(format: "%.0f km/h", maxSpeed),
                    run.avgSpeedKmh.map { String(format: "Ø %.0f km/h", $0) } ?? "GPS"
                )
            } else {
                kpiCard(
                    "Umkanten",
                    run.avgEdgeTransitionSeconds.map { String(format: "%.2f s", $0) } ?? "—",
                    "Schlag-Peak \(String(format: "%.2f g", run.peakImpactG))"
                )
            }
        }
    }

    private var timelineChartCard: some View {
        SensorCard(title: "Verlauf", trailingText: SkiFormat.duration(run.duration)) {
            VStack(spacing: 12) {
                Picker("Messwert", selection: $chartMode) {
                    ForEach(TimelineMetric.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if run.samples.count < 2 {
                    Text("Zu wenige Messpunkte für einen Verlauf.")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                } else {
                    switch chartMode {
                    case .edge:
                        Chart {
                            RuleMark(y: .value("Neutral", 0))
                                .foregroundStyle(Color.secondary.opacity(0.3))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))

                            ForEach(run.samples) { sample in
                                LineMark(
                                    x: .value("Zeit", sample.elapsedSeconds),
                                    y: .value("Schräglage", sample.signedEdgeAngleDeg)
                                )
                                .foregroundStyle(Color.accentColor)
                                .interpolationMethod(.catmullRom)
                            }
                        }
                        .chartYScale(domain: -70...70)
                        .chartXAxisLabel("s")
                        .chartYAxisLabel("°")
                        .frame(height: 190)

                    case .gForce:
                        Chart {
                            RuleMark(y: .value("1g", 1.0))
                                .foregroundStyle(Color.secondary.opacity(0.35))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))

                            ForEach(run.samples) { sample in
                                AreaMark(
                                    x: .value("Zeit", sample.elapsedSeconds),
                                    yStart: .value("Basis", 0),
                                    yEnd: .value("G", sample.gForce)
                                )
                                .foregroundStyle(Color.accentColor.opacity(0.14))

                                LineMark(
                                    x: .value("Zeit", sample.elapsedSeconds),
                                    y: .value("G", sample.gForce)
                                )
                                .foregroundStyle(Color.accentColor)
                                .interpolationMethod(.catmullRom)
                            }
                        }
                        .chartXAxisLabel("s")
                        .chartYAxisLabel("g")
                        .frame(height: 190)

                    case .altitudeSpeed:
                        let altSamples = run.samples.filter { $0.altitudeMeters != nil }
                        if altSamples.count >= 2 {
                            Chart(altSamples) { sample in
                                LineMark(
                                    x: .value("Zeit", sample.elapsedSeconds),
                                    y: .value("Höhe", sample.altitudeMeters ?? 0)
                                )
                                .foregroundStyle(Color.accentColor)
                                .interpolationMethod(.catmullRom)
                            }
                            .chartXAxisLabel("s")
                            .chartYAxisLabel("m")
                            .frame(height: 190)
                        } else {
                            let speedSamples = run.samples.filter { $0.speedKmh != nil }
                            if speedSamples.count >= 2 {
                                Chart(speedSamples) { sample in
                                    LineMark(
                                        x: .value("Zeit", sample.elapsedSeconds),
                                        y: .value("Tempo", sample.speedKmh ?? 0)
                                    )
                                    .foregroundStyle(Color.accentColor)
                                }
                                .chartXAxisLabel("s")
                                .chartYAxisLabel("km/h")
                                .frame(height: 190)
                            } else {
                                Text("Für diese Abfahrt liegen keine Höhen-/GPS-Daten vor.")
                                    .font(.footnote)
                                    .foregroundStyle(.tertiary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 32)
                            }
                        }
                    }
                }
            }
        }
    }

    private var symmetryCard: some View {
        let leftTurns = run.turns.filter { $0.direction == .left }
        let rightTurns = run.turns.filter { $0.direction == .right }
        let avgGLeft = leftTurns.isEmpty ? 0 : leftTurns.reduce(0.0) { $0 + $1.peakGForce } / Double(leftTurns.count)
        let avgGRight = rightTurns.isEmpty ? 0 : rightTurns.reduce(0.0) { $0 + $1.peakGForce } / Double(rightTurns.count)

        return SensorCard(
            title: "Links vs. Rechts",
            trailingText: run.symmetryPercent.map { "\($0)% Symmetrie" }
        ) {
            VStack(spacing: 12) {
                Text(run.symmetryNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                comparisonRow("Kurven", left: Double(run.leftTurnCount), right: Double(run.rightTurnCount), format: "%.0f")
                comparisonRow("Ø Schräglage", left: run.avgEdgeLeftDeg, right: run.avgEdgeRightDeg, format: "%.0f°")
                comparisonRow("Max Schräglage", left: run.maxEdgeLeftDeg, right: run.maxEdgeRightDeg, format: "%.0f°")
                comparisonRow("Ø G-Kraft", left: avgGLeft, right: avgGRight, format: "%.2f g")

                Divider().opacity(0.5)

                HStack {
                    Text("Umkantzeit Ø")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(run.avgEdgeTransitionSeconds.map { String(format: "%.2f s", $0) } ?? "—")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.primary)
                }
                HStack {
                    Text("Laufruhe")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(run.chatterLabel) (\(String(format: "%.2f", run.avgChatterIndex)))")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.primary)
                }
                if let maxSpeed = run.maxSpeedKmh {
                    HStack {
                        Text("Tempo Max / Ø")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(String(format: "%.0f / %.0f km/h", maxSpeed, run.avgSpeedKmh ?? 0))
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
    }

    private var jumpsCard: some View {
        SensorCard(title: "Sprünge", trailingText: "\(run.jumps.count)") {
            VStack(spacing: 8) {
                ForEach(Array(run.jumps.enumerated()), id: \.element.id) { idx, jump in
                    HStack {
                        Text("#\(idx + 1)")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 30, alignment: .leading)
                        Text(String(format: "%.2f s Airtime", jump.airtimeSeconds))
                            .font(.footnote.weight(.medium).monospacedDigit())
                        Spacer()
                        Text(String(format: "~%.1f m · %.2f g", jump.estimatedHeightMeters, jump.landingGForce))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var turnsDisclosureCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            DisclosureGroup(isExpanded: $showTurns) {
                VStack(spacing: 8) {
                    Divider()
                        .opacity(0.5)
                        .padding(.top, 8)
                        .padding(.bottom, 2)

                    if run.turns.isEmpty {
                        Text("Keine erkannten Kurven.")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(run.turns) { turn in
                            HStack(spacing: 8) {
                                Text("#\(turn.index)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 30, alignment: .leading)

                                Text(turn.direction.badge)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(turn.direction == .left ? .primary : Color.accentColor)
                                    .frame(width: 22, height: 22)
                                    .background(
                                        Circle()
                                            .fill(Color.secondary.opacity(0.12))
                                    )

                                Text(String(format: "%.0f°", turn.peakEdgeAngleDeg))
                                    .font(.footnote.weight(.medium).monospacedDigit())
                                    .frame(width: 36, alignment: .trailing)

                                Text(String(format: "%.2f g", turn.peakGForce))
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 52, alignment: .trailing)

                                Text(String(format: "%.1f s", turn.duration))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 40, alignment: .trailing)

                                Spacer()

                                Text("\(turn.carvingScore)")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }
            } label: {
                HStack {
                    Text("Einzelkurven")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(run.turnCount)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .tint(.secondary)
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

    // MARK: - Helpers

    private func kpiCard(_ title: String, _ value: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(subtitle)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .padding(14)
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

    private func comparisonRow(_ label: String, left: Double, right: Double, format: String) -> some View {
        let total = max(left + right, 1e-6)
        let leftFrac = left / total

        return VStack(spacing: 4) {
            HStack {
                Text(String(format: format, left))
                    .font(.caption.weight(.medium).monospacedDigit())
                    .frame(width: 56, alignment: .leading)
                Spacer()
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: format, right))
                    .font(.caption.weight(.medium).monospacedDigit())
                    .frame(width: 56, alignment: .trailing)
            }

            GeometryReader { geo in
                let w = geo.size.width
                HStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.primary.opacity(0.32))
                        .frame(width: max(0, w * leftFrac - 1), height: 4)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.accentColor)
                        .frame(width: max(0, w * (1 - leftFrac) - 1), height: 4)
                }
            }
            .frame(height: 4)
        }
    }
}
