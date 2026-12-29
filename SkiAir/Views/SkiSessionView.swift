import SwiftUI

enum SkiFormat {
    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func meters(_ value: Double) -> String {
        if value >= 1000 {
            return String(format: "%.2f km", value / 1000.0)
        }
        return String(format: "%.0f m", value)
    }

    static func vertical(_ value: Double) -> String {
        String(format: "%.0f hm", value)
    }

    static func dateShort(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_CH")
        formatter.dateFormat = "d. MMM, HH:mm"
        return formatter.string(from: date)
    }

    static func timeOnly(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_CH")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

struct SkiSessionView: View {
    @ObservedObject var coordinator: SkiRecordingCoordinator
    let onOpenHistory: (SkiSession) -> Void

    @State private var showCalibration = false
    @State private var showChecklist = false
    @State private var confirmEndSession = false

    private var isConnected: Bool {
        coordinator.motionService.connectionState == .connected
    }

    private var telemetry: LiveSkiTelemetry {
        coordinator.liveTelemetry
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let draft = coordinator.sessionStore.recoveredDraft, !coordinator.isRecording {
                        recoveredDraftCard(draft)
                    }

                    statusStripCard

                    if coordinator.isRecording {
                        activeRecordingView
                    } else {
                        idleLandingView
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("SkiAir")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showCalibration = true
                    } label: {
                        Image(systemName: "level")
                            .foregroundStyle(.primary)
                            .accessibilityLabel("Skischuh kalibrieren")
                    }
                }
            }
            .sheet(isPresented: $showCalibration) {
                CalibrationSheetView(coordinator: coordinator)
            }
            .alert("Skitag beenden?", isPresented: $confirmEndSession) {
                Button("Abbrechen", role: .cancel) {}
                Button("Beenden & speichern", role: .destructive) {
                    if let saved = coordinator.endSkiDay(), (saved.runCount > 0 || saved.totalTurns > 0) {
                        onOpenHistory(saved)
                    }
                }
            } message: {
                Text("Die laufende Aufzeichnung wird beendet und in deiner Analyse gespeichert.")
            }
        }
    }

    // MARK: - Status Strip

    private var statusStripCard: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                Text(isConnected ? coordinator.motionService.snapshot.sensorLocation.badge + " · AirPods" : coordinator.motionService.connectionState.label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if coordinator.useGPS {
                let gpsLabel: String = {
                    if let alt = coordinator.locationService.currentAltitudeMeters, telemetry.gpsActive {
                        return String(format: "GPS · %.0f m", alt)
                    } else if coordinator.locationService.hasAnyLocationPermission {
                        return "GPS"
                    } else {
                        return "GPS aus"
                    }
                }()
                compactPill(gpsLabel, active: telemetry.gpsActive)
            }

            let calLabel: String = {
                guard let cal = coordinator.sessionStore.calibration else { return "Unkalib." }
                return cal.isTwoAxis ? "2-Achsen" : "1-Achse"
            }()
            compactPill(calLabel, active: coordinator.sessionStore.calibration != nil)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(cardBackground(radius: 14))
    }

    // MARK: - Idle View

    private var idleLandingView: some View {
        VStack(spacing: 14) {
            SensorCard(title: "Schräglagen-Vorschau", trailingText: coordinator.sessionStore.calibration?.isTwoAxis == true ? "2-Achsen" : "Auto") {
                EdgeInclinometerView(
                    signedEdgeDegrees: telemetry.signedEdgeAngleDeg,
                    maxLeftDegrees: 0,
                    maxRightDegrees: 0,
                    isConnected: isConnected
                )
            }

            VStack(spacing: 10) {
                Button {
                    coordinator.startSkiDay()
                } label: {
                    Label("Skitag starten", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled(coordinator.motionService.connectionState == .unsupported || coordinator.motionService.connectionState == .permissionDenied)

                Button {
                    showCalibration = true
                } label: {
                    Label("Skischuh kalibrieren", systemImage: "scope")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                }
                .buttonStyle(.bordered)
            }

            if coordinator.motionService.connectionState == .permissionDenied {
                Button {
                    coordinator.motionService.openAppSettings()
                } label: {
                    Label("Bewegungs-Zugriff in Einstellungen öffnen", systemImage: "gear")
                        .font(.footnote.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            checklistCard

            if let latest = coordinator.sessionStore.sessions.first {
                Button {
                    onOpenHistory(latest)
                } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Letzter Skitag")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }

                        HStack(alignment: .firstTextBaseline) {
                            Text(latest.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(latest.runCount) Fahrten · \(latest.totalTurns) Kurven")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 16) {
                            miniMetric("Max °", String(format: "%.0f°", latest.maxEdgeAngleDeg))
                            miniMetric("Max g", String(format: "%.2f g", latest.maxGForce))
                            miniMetric("Höhenmeter", SkiFormat.vertical(latest.totalVerticalDropMeters))
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(cardBackground(radius: 16))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var checklistCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            DisclosureGroup(isExpanded: $showChecklist) {
                VStack(alignment: .leading, spacing: 10) {
                    Divider()
                        .opacity(0.5)
                        .padding(.top, 8)
                        .padding(.bottom, 2)

                    checklistRow(
                        icon: "ear.trianglebadge.exclamationmark",
                        title: "Automatische Ohrerkennung aus",
                        detail: "Einstellungen → Bluetooth → AirPods Pro → Automatische Ohrerkennung deaktivieren. Sonst schaltet Apple den Sensor am Skischuh ab."
                    )
                    checklistRow(
                        icon: "scope",
                        title: "Fest am Skischuh befestigen & kalibrieren",
                        detail: "Den AirPod (L oder R) rutschfest am Schaft/Rist fixieren und danach kurz die 2-Schritt-Kalibrierung ausführen."
                    )
                    checklistRow(
                        icon: "location",
                        title: "Standort «Immer» für die Jackentasche",
                        detail: "Erlaube Ortungsdienste auf «Immer», damit GPS und AirPods-Daten auch bei gesperrtem Display weiterlaufen."
                    )
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checklist")
                        .foregroundStyle(.secondary)
                    Text("Skischuh-Checkliste")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .tint(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground(radius: 16))
    }

    private func checklistRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.footnote)
                .foregroundStyle(Color.accentColor)
                .frame(width: 20)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Active Recording View

    private var activeRecordingView: some View {
        VStack(spacing: 14) {
            // Phase + Timer bar
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(phaseColor)
                        .frame(width: 8, height: 8)
                    Text(phaseTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule(style: .continuous)
                        .fill(phaseColor.opacity(0.14))
                )

                Spacer()

                Text(SkiFormat.duration(telemetry.sessionElapsed))
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            // Hero Inclinometer
            SensorCard(
                title: "Schräglage",
                trailingText: telemetry.currentRunMaxEdgeDeg > 1 ? String(format: "Max %.0f°", telemetry.currentRunMaxEdgeDeg) : "°"
            ) {
                EdgeInclinometerView(
                    signedEdgeDegrees: telemetry.signedEdgeAngleDeg,
                    maxLeftDegrees: telemetry.currentRunMaxEdgeDeg,
                    maxRightDegrees: telemetry.currentRunMaxEdgeDeg,
                    isConnected: isConnected
                )
            }

            // 2-Column KPI Grid
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                kpiTile(
                    title: "G-Kraft",
                    value: String(format: "%.2f g", telemetry.smoothGForce),
                    subtitle: String(format: "Max %.2f g", telemetry.sessionMaxG)
                )
                kpiTile(
                    title: "Kurven",
                    value: "\(telemetry.totalTurns)",
                    subtitle: "L \(telemetry.totalLeftTurns) · R \(telemetry.totalRightTurns)"
                )
                kpiTile(
                    title: "Abfahrten",
                    value: "\(telemetry.totalRuns)",
                    subtitle: telemetry.currentRunTurns > 0 ? "Laufend: \(telemetry.currentRunTurns) K." : "Automatisch"
                )
                if let speed = telemetry.currentSpeedKmh, telemetry.gpsActive {
                    kpiTile(
                        title: "Tempo",
                        value: String(format: "%.0f km/h", speed),
                        subtitle: telemetry.sessionMaxSpeedKmh.map { String(format: "Max %.0f km/h", $0) } ?? "GPS live"
                    )
                } else {
                    kpiTile(
                        title: "Laufruhe",
                        value: SkiRun.chatterDescription(for: telemetry.chatterIndex),
                        subtitle: String(format: "Index %.2f", telemetry.chatterIndex)
                    )
                }
                kpiTile(
                    title: "Höhenmeter ↓",
                    value: SkiFormat.vertical(telemetry.sessionVerticalDrop),
                    subtitle: telemetry.currentAltitudeMeters.map { String(format: "Aktuell %.0f m", $0) } ?? "Baro/GPS"
                )
                kpiTile(
                    title: "Sprünge",
                    value: "\(telemetry.totalJumps)",
                    subtitle: telemetry.totalJumps == 1 ? "Erkannt" : "Erkannt"
                )
            }

            // Last detected turn strip
            if let last = telemetry.lastTurn {
                HStack {
                    Text("Letzte Kurve")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(last.direction.badge) · \(String(format: "%.0f°", last.peakEdgeAngleDeg)) · \(String(format: "%.2f g", last.peakGForce)) · Score \(last.carvingScore)")
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(cardBackground(radius: 12))
            }

            // Controls
            HStack(spacing: 10) {
                Button {
                    if coordinator.isRecordingPaused {
                        coordinator.resumeSkiDay()
                    } else {
                        coordinator.pauseSkiDay()
                    }
                } label: {
                    Label(
                        coordinator.isRecordingPaused ? "Weiter" : "Pause",
                        systemImage: coordinator.isRecordingPaused ? "play.fill" : "pause.fill"
                    )
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                }
                .buttonStyle(.bordered)

                Button {
                    coordinator.splitRun()
                } label: {
                    Label("Neue Fahrt", systemImage: "flag")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
                .buttonStyle(.bordered)
                .disabled(coordinator.isRecordingPaused)

                Button(role: .destructive) {
                    confirmEndSession = true
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.subheadline.weight(.medium))
                        .frame(width: 48, height: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .accessibilityLabel("Skitag beenden")
            }
        }
    }

    private func recoveredDraftCard(_ draft: SkiSession) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Unterbrochener Skitag gefunden")
                .font(.subheadline.weight(.semibold))
            Text("\(draft.title) · \(draft.runCount) Fahrten · \(draft.totalTurns) Kurven")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button("Speichern") {
                    coordinator.sessionStore.acceptRecoveredDraft()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("Verwerfen", role: .destructive) {
                    coordinator.sessionStore.discardRecoveredDraft()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground(radius: 14))
    }

    // MARK: - Helpers

    private var phaseTitle: String {
        if coordinator.isRecordingPaused {
            return "Pause"
        }
        if telemetry.phase == .skiing && telemetry.currentRunNumber > 0 {
            return "Abfahrt #\(telemetry.currentRunNumber)"
        }
        return telemetry.phase.label
    }

    private var phaseColor: Color {
        if coordinator.isRecordingPaused {
            return .secondary
        }
        switch telemetry.phase {
        case .skiing: return .green
        case .lift: return .blue
        case .paused: return .secondary
        case .idle: return .orange
        }
    }

    private var statusColor: Color {
        switch coordinator.motionService.connectionState {
        case .connected: return .green
        case .waitingForHeadphones: return .orange
        case .paused: return .secondary
        case .permissionDenied, .unsupported: return .red
        }
    }

    private func compactPill(_ text: String, active: Bool) -> some View {
        Text(text)
            .font(.caption2.weight(.medium).monospacedDigit())
            .foregroundStyle(active ? .primary : .secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .fill(active ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.12))
            )
    }

    private func kpiTile(title: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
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
        .background(cardBackground(radius: 16))
    }

    private func miniMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(.primary)
        }
    }

    private func cardBackground(radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color(uiColor: .secondarySystemGroupedBackground))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.75)
            )
    }
}
