import SwiftUI

struct SensorMonitorView: View {
    @ObservedObject var coordinator: SkiRecordingCoordinator
    @AppStorage("rotationUnit") private var rotationUnitRaw: String = RotationUnit.degreesPerSecond.rawValue
    @State private var showDetails: Bool = false
    @State private var showCalibration: Bool = false

    private var motionService: HeadphoneMotionService {
        coordinator.motionService
    }

    private var rotationUnit: RotationUnit {
        RotationUnit(rawValue: rotationUnitRaw) ?? .degreesPerSecond
    }

    private var isConnected: Bool {
        motionService.connectionState == .connected
    }

    private var canToggleStreaming: Bool {
        motionService.connectionState != .unsupported && motionService.connectionState != .permissionDenied
    }

    private var canCalibrate: Bool {
        isConnected && motionService.sampleCount > 0
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    bootPreviewCard
                    statusCard

                    if shouldShowContextHint {
                        hintCard
                    }

                    attitudeCard
                    accelerationCard
                    rotationCard
                    gravityCard
                    detailsCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Sensor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Einheit Drehrate", selection: $rotationUnitRaw) {
                            ForEach(RotationUnit.allCases) { unit in
                                Text(unit.menuTitle).tag(unit.rawValue)
                            }
                        }

                        Toggle("Display aktiv halten", isOn: $coordinator.motionService.keepScreenAwake)
                        Toggle("GPS für Abfahrten nutzen", isOn: $coordinator.useGPS)
                        Toggle("Im Hintergrund aufzeichnen", isOn: $coordinator.keepAliveInBackground)

                        Divider()

                        Button(role: .destructive) {
                            motionService.resetCalibration()
                        } label: {
                            Label("Nullpunkt zurücksetzen", systemImage: "arrow.counterclockwise")
                        }
                        .disabled(!motionService.isCalibrated)

                        Button(role: .destructive) {
                            coordinator.resetBootCalibration()
                        } label: {
                            Label("Skischuh-Kalibrierung löschen", systemImage: "trash")
                        }
                        .disabled(coordinator.sessionStore.calibration == nil)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.body)
                            .foregroundStyle(.primary)
                            .accessibilityLabel("Optionen")
                    }
                }
            }
            .sheet(isPresented: $showCalibration) {
                CalibrationSheetView(coordinator: coordinator)
            }
        }
    }

    // MARK: - Cards

    private var bootPreviewCard: some View {
        let t = coordinator.liveTelemetry
        return SensorCard(
            title: "Skischuh-Vorschau",
            trailingText: coordinator.sessionStore.calibration?.isTwoAxis == true ? "2-Achsen" : (coordinator.sessionStore.calibration != nil ? "1-Achse" : "Auto")
        ) {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    previewMetric("Schräglage", String(format: "%.0f°", t.absEdgeAngleDeg))
                    Divider().frame(height: 28).opacity(0.5)
                    previewMetric("Gesamt-G", String(format: "%.2f g", t.smoothGForce))
                    Divider().frame(height: 28).opacity(0.5)
                    previewMetric("Welt-Yaw", String(format: "%+.0f°/s", t.worldYawRateDegPerSec))
                }

                Button {
                    showCalibration = true
                } label: {
                    Label("Skischuh kalibrieren", systemImage: "scope")
                        .font(.footnote.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func previewMetric(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(isConnected ? .primary : .tertiary)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 2) {
                    Text(motionService.connectionState.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    if let deviceName = motionService.connectedDeviceName {
                        Text(deviceName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if isConnected {
                        Text("AirPods Bewegungssensor aktiv")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                if isConnected {
                    HStack(spacing: 6) {
                        statusPill(motionService.snapshot.sensorLocation.badge + " · " + motionService.snapshot.sensorLocation.label)
                        if motionService.sampleRateHz > 0 {
                            statusPill(String(format: "%.0f Hz", motionService.sampleRateHz))
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    motionService.toggleStreaming()
                } label: {
                    Label(
                        motionService.isStreaming ? "Pause" : "Start",
                        systemImage: motionService.isStreaming ? "pause.fill" : "play.fill"
                    )
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(!canToggleStreaming)

                Button {
                    motionService.calibrate()
                } label: {
                    Label(
                        motionService.isCalibrated ? "Kalibriert" : "Nullpunkt",
                        systemImage: "scope"
                    )
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                }
                .buttonStyle(.bordered)
                .tint(motionService.isCalibrated ? .accentColor : .primary)
                .controlSize(.regular)
                .disabled(!canCalibrate)

                if motionService.isCalibrated {
                    Button {
                        motionService.resetCalibration()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.subheadline.weight(.medium))
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .accessibilityLabel("Nullpunkt zurücksetzen")
                }
            }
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

    private var shouldShowContextHint: Bool {
        switch motionService.connectionState {
        case .waitingForHeadphones, .permissionDenied, .unsupported:
            return true
        case .paused, .connected:
            return motionService.lastErrorMessage != nil
        }
    }

    private var hintCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(motionService.lastErrorMessage ?? motionService.connectionState.detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if motionService.connectionState == .permissionDenied {
                Button {
                    motionService.openAppSettings()
                } label: {
                    Label("Einstellungen öffnen", systemImage: "gear")
                        .font(.footnote.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.75)
        )
    }

    private var attitudeCard: some View {
        SensorCard(
            title: "Ausrichtung",
            trailingText: motionService.isCalibrated ? "Referenz 0° · °" : "°"
        ) {
            VStack(spacing: 16) {
                HStack {
                    Spacer()
                    AttitudeReticleView(
                        pitchDegrees: motionService.snapshot.attitude.pitchDegrees,
                        rollDegrees: motionService.snapshot.attitude.rollDegrees,
                        yawDegrees: motionService.snapshot.attitude.yawDegrees,
                        isConnected: isConnected
                    )
                    Spacer()
                }

                Divider().opacity(0.5)

                VStack(spacing: 10) {
                    AxisRowView(
                        label: "Pitch (Nicken)",
                        value: motionService.snapshot.attitude.pitchDegrees,
                        referenceRange: 90,
                        decimals: 1,
                        unitSuffix: "°",
                        labelWidth: 104,
                        isDimmed: !isConnected
                    )
                    AxisRowView(
                        label: "Roll (Neigen)",
                        value: motionService.snapshot.attitude.rollDegrees,
                        referenceRange: 90,
                        decimals: 1,
                        unitSuffix: "°",
                        labelWidth: 104,
                        isDimmed: !isConnected
                    )
                    AxisRowView(
                        label: "Yaw (Drehen)",
                        value: motionService.snapshot.attitude.yawDegrees,
                        referenceRange: 180,
                        decimals: 1,
                        unitSuffix: "°",
                        labelWidth: 104,
                        isDimmed: !isConnected
                    )
                }
            }
        }
    }

    private var accelerationCard: some View {
        let acc = motionService.snapshot.userAcceleration
        let magnitudeG = acc.magnitude
        let magnitudeMs2 = magnitudeG * 9.80665

        return SensorCard(title: "Beschleunigung", trailingText: "g") {
            VStack(spacing: 10) {
                AxisRowView(label: "X", value: acc.x, referenceRange: 2.0, decimals: 2, labelWidth: 24, isDimmed: !isConnected)
                AxisRowView(label: "Y", value: acc.y, referenceRange: 2.0, decimals: 2, labelWidth: 24, isDimmed: !isConnected)
                AxisRowView(label: "Z", value: acc.z, referenceRange: 2.0, decimals: 2, labelWidth: 24, isDimmed: !isConnected)

                Divider().opacity(0.5).padding(.vertical, 2)

                HStack(alignment: .firstTextBaseline) {
                    Text("Gesamt |a|")
                        .font(.subheadline)
                        .foregroundStyle(isConnected ? .secondary : .tertiary)
                    Spacer()
                    Text(String(format: "%.2f g", magnitudeG))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(isConnected ? .primary : .tertiary)
                    Text("·")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                    Text(String(format: "%.2f m/s²", magnitudeMs2))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(isConnected ? .secondary : .tertiary)
                }
            }
        }
    }

    private var rotationCard: some View {
        let rot = motionService.snapshot.rotationRate
        let unit = rotationUnit

        return SensorCard(title: "Drehrate", trailingText: unit.symbol) {
            VStack(spacing: 10) {
                AxisRowView(label: "X", value: unit.convert(radiansPerSecond: rot.x), referenceRange: unit.barReferenceRange, decimals: unit == .degreesPerSecond ? 1 : 2, labelWidth: 24, isDimmed: !isConnected)
                AxisRowView(label: "Y", value: unit.convert(radiansPerSecond: rot.y), referenceRange: unit.barReferenceRange, decimals: unit == .degreesPerSecond ? 1 : 2, labelWidth: 24, isDimmed: !isConnected)
                AxisRowView(label: "Z", value: unit.convert(radiansPerSecond: rot.z), referenceRange: unit.barReferenceRange, decimals: unit == .degreesPerSecond ? 1 : 2, labelWidth: 24, isDimmed: !isConnected)
            }
        }
    }

    private var gravityCard: some View {
        let g = motionService.snapshot.gravity

        return SensorCard(title: "Schwerkraft", trailingText: "g") {
            VStack(spacing: 10) {
                AxisRowView(label: "X", value: g.x, referenceRange: 1.0, decimals: 2, labelWidth: 24, isDimmed: !isConnected)
                AxisRowView(label: "Y", value: g.y, referenceRange: 1.0, decimals: 2, labelWidth: 24, isDimmed: !isConnected)
                AxisRowView(label: "Z", value: g.z, referenceRange: 1.0, decimals: 2, labelWidth: 24, isDimmed: !isConnected)
            }
        }
    }

    private var detailsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            DisclosureGroup(isExpanded: $showDetails) {
                VStack(spacing: 10) {
                    Divider().opacity(0.5).padding(.top, 10).padding(.bottom, 2)

                    detailRow(
                        "Quaternion (x, y, z, w)",
                        String(
                            format: "%.3f, %.3f, %.3f, %.3f",
                            motionService.snapshot.quaternion.x,
                            motionService.snapshot.quaternion.y,
                            motionService.snapshot.quaternion.z,
                            motionService.snapshot.quaternion.w
                        )
                    )
                    detailRow("Aktiver Sensor", motionService.snapshot.sensorLocation.label)

                    if motionService.activityState != .unavailable {
                        HStack {
                            Text("Aktivität")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Label(motionService.activityState.label, systemImage: motionService.activityState.symbolName)
                                .font(.footnote)
                                .foregroundStyle(.primary)
                        }
                    }

                    detailRow("Messwerte", "\(motionService.sampleCount)")
                    detailRow(
                        "Zeitstempel",
                        motionService.snapshot.timestamp > 0
                            ? String(format: "%.2f s", motionService.snapshot.timestamp)
                            : "—"
                    )
                }
            } label: {
                Text("Details")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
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

    private var statusColor: Color {
        switch motionService.connectionState {
        case .connected: return .green
        case .waitingForHeadphones: return .orange
        case .paused: return .secondary
        case .permissionDenied, .unsupported: return .red
        }
    }

    private func statusPill(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.medium).monospacedDigit())
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.secondary.opacity(0.12))
            )
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }
}
