import Charts
import SwiftUI

struct SessionDetailView: View {
    let session: SkiSession

    @State private var chartMetric: RunChartMetric = .edge

    private enum RunChartMetric: String, CaseIterable, Identifiable {
        case edge = "Schräglage"
        case gForce = "G-Kraft"
        case turns = "Kurven"

        var id: String { rawValue }
    }

    private var csvItem: CSVExportItem {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmm"
        let filename = "SkiAir_\(formatter.string(from: session.startTime)).csv"
        return CSVExportItem(filename: filename, csvText: session.exportCSV())
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                heroSummaryCard
                symmetryAndTechniqueCard

                if !session.runs.isEmpty {
                    runComparisonChartCard
                }

                runsListCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(session.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(
                    item: csvItem,
                    preview: SharePreview(csvItem.filename, image: Image(systemName: "tablecells"))
                ) {
                    Image(systemName: "square.and.arrow.up")
                        .foregroundStyle(.primary)
                        .accessibilityLabel("CSV exportieren")
                }
            }
        }
        .navigationDestination(for: SkiRun.self) { run in
            RunDetailView(run: run)
        }
    }

    private var heroSummaryCard: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            kpiCard("Abfahrten", "\(session.runCount)", "Fahrzeit \(SkiFormat.duration(session.totalSkiingDuration))")
            kpiCard("Kurven", "\(session.totalTurns)", "L \(session.leftTurnCount) · R \(session.rightTurnCount)")
            kpiCard("Max Schräglage", String(format: "%.0f°", session.maxEdgeAngleDeg), String(format: "Ø %.0f°", session.avgPeakEdgeAngleDeg))
            kpiCard("Max G-Kraft", String(format: "%.2f g", session.maxGForce), String(format: "Ø Kurve %.2f g", session.avgTurnGForce))
            if session.totalVerticalDropMeters >= 10 {
                kpiCard("Höhenmeter ↓", SkiFormat.vertical(session.totalVerticalDropMeters), SkiFormat.meters(session.totalDistanceMeters))
            } else {
                kpiCard("Carving-Score", "\(session.avgCarvingScore)", session.chatterLabel)
            }
            if let maxSpeed = session.maxSpeedKmh {
                kpiCard("Max Tempo", String(format: "%.0f km/h", maxSpeed), "\(session.totalJumps) Sprünge")
            } else {
                kpiCard("Sprünge", "\(session.totalJumps)", session.longestAirtimeSeconds > 0 ? String(format: "Max %.2f s Air", session.longestAirtimeSeconds) : "Keine")
            }
        }
    }

    private var symmetryAndTechniqueCard: some View {
        SensorCard(
            title: "Links vs. Rechts & Technik",
            trailingText: session.symmetryPercent.map { "\($0)% Symmetrie" }
        ) {
            VStack(spacing: 12) {
                Text(session.symmetryNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                comparisonRow("Kurven", left: Double(session.leftTurnCount), right: Double(session.rightTurnCount), format: "%.0f")
                comparisonRow("Ø Schräglage", left: session.avgEdgeLeftDeg, right: session.avgEdgeRightDeg, format: "%.0f°")
                comparisonRow("Max Schräglage", left: session.maxEdgeLeftDeg, right: session.maxEdgeRightDeg, format: "%.0f°")
                comparisonRow("Ø G-Kraft", left: session.avgGLeft, right: session.avgGRight, format: "%.2f g")

                Divider().opacity(0.5)

                techniqueRow("Carving-Score Ø", "\(session.avgCarvingScore) / 100")
                techniqueRow("Rhythmus", String(format: "%.1f Kurven/min", session.turnsPerMinute))
                techniqueRow("Umkantzeit Ø", session.avgEdgeTransitionSeconds.map { String(format: "%.2f s", $0) } ?? "—")
                techniqueRow("Laufruhe", "\(session.chatterLabel) (\(String(format: "%.2f", session.avgChatterIndex)))")
                techniqueRow("Schlag-Peak", String(format: "%.2f g", session.peakImpactG))
                techniqueRow("Liftzeit / Pause", "\(SkiFormat.duration(session.totalLiftDuration)) / \(SkiFormat.duration(session.totalPausedDuration))")

                if session.totalJumps > 0 {
                    techniqueRow("Sprünge (Max Airtime)", String(format: "%d (%.2f s)", session.totalJumps, session.longestAirtimeSeconds))
                }
            }
        }
    }

    private var runComparisonChartCard: some View {
        SensorCard(title: "Abfahrten im Vergleich", trailingText: "\(session.runCount)") {
            VStack(spacing: 12) {
                Picker("Kennzahl", selection: $chartMetric) {
                    ForEach(RunChartMetric.allCases) { metric in
                        Text(metric.rawValue).tag(metric)
                    }
                }
                .pickerStyle(.segmented)

                Chart(session.runs) { run in
                    switch chartMetric {
                    case .edge:
                        BarMark(
                            x: .value("Fahrt", "#\(run.runNumber)"),
                            y: .value("Schräglage", run.maxEdgeAngleDeg)
                        )
                        .foregroundStyle(Color.accentColor)
                        .cornerRadius(4)

                    case .gForce:
                        BarMark(
                            x: .value("Fahrt", "#\(run.runNumber)"),
                            y: .value("G-Kraft", run.maxGForce)
                        )
                        .foregroundStyle(Color.accentColor)
                        .cornerRadius(4)

                    case .turns:
                        BarMark(
                            x: .value("Fahrt", "#\(run.runNumber)"),
                            y: .value("Kurven", run.turnCount)
                        )
                        .foregroundStyle(Color.accentColor)
                        .cornerRadius(4)
                    }
                }
                .chartYAxisLabel(chartMetric == .edge ? "°" : (chartMetric == .gForce ? "g" : ""))
                .frame(height: 170)
            }
        }
    }

    private var runsListCard: some View {
        SensorCard(title: "Abfahrten", trailingText: "\(session.runCount)") {
            if session.runs.isEmpty {
                Text("Keine einzelnen Abfahrten aufgezeichnet.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(session.runs.enumerated()), id: \.element.id) { idx, run in
                        if idx > 0 {
                            Divider().opacity(0.45)
                        }
                        NavigationLink(value: run) {
                            HStack(spacing: 10) {
                                Text("#\(run.runNumber)")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.primary)
                                    .frame(width: 28, alignment: .leading)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(SkiFormat.timeOnly(run.startTime)) · \(SkiFormat.duration(run.duration))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    HStack(spacing: 10) {
                                        Text("\(run.turnCount) K. (\(run.leftTurnCount)L/\(run.rightTurnCount)R)")
                                        Text(String(format: "%.0f°", run.maxEdgeAngleDeg))
                                        Text(String(format: "%.2f g", run.maxGForce))
                                        if run.verticalDropMeters >= 10 {
                                            Text(SkiFormat.vertical(run.verticalDropMeters))
                                        }
                                    }
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                                }

                                Spacer()

                                Text("\(run.carvingScore)")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(Color.accentColor)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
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

    private func techniqueRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.primary)
        }
    }
}
