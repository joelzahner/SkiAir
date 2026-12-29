import SwiftUI

struct CalibrationSheetView: View {
    @ObservedObject var coordinator: SkiRecordingCoordinator
    @Environment(\.dismiss) private var dismiss

    private var isConnected: Bool {
        coordinator.motionService.connectionState == .connected
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    headerCard
                    stepOneCard
                    stepTwoCard

                    if case let .failed(message) = coordinator.calibrationState {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color.red.opacity(0.08))
                            )
                    }

                    if coordinator.sessionStore.calibration != nil {
                        Button(role: .destructive) {
                            coordinator.resetBootCalibration()
                        } label: {
                            Label("Kalibrierung zurücksetzen", systemImage: "arrow.counterclockwise")
                                .font(.subheadline)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Skischuh kalibrieren")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fertig") {
                        coordinator.cancelCalibrationCapture()
                        dismiss()
                    }
                    .fontWeight(.medium)
                }
            }
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(isConnected ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(isConnected ? "AirPods verbunden" : "Bitte AirPods Pro 2 verbinden")
                    .font(.subheadline.weight(.medium))
            }

            Text("Durch die 2-Schritt-Kalibrierung erkennt SkiAir exakt, wie der AirPod am Skischuh befestigt ist — auch kopfüber oder schräg.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    private var stepOneCard: some View {
        let isDone = coordinator.sessionStore.calibration != nil
        let capturingProgress: Double? = {
            if case let .capturingNeutral(p) = coordinator.calibrationState { return p }
            return nil
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Schritt 1 · Neutralstellung")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if isDone {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }

            Text("Stelle den Skischuh flach und gerade auf den Boden. Halte ihn kurz ruhig, während SkiAir die Senkrechte misst.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let progress = capturingProgress {
                ProgressView(value: progress)
                    .tint(.accentColor)
            }

            Button {
                coordinator.beginNeutralCalibration()
            } label: {
                Text(capturingProgress != nil ? "Messe…" : (isDone ? "Schritt 1 wiederholen" : "Neutral messen"))
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!isConnected || capturingProgress != nil)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    private var stepTwoCard: some View {
        let hasStepOne = coordinator.sessionStore.calibration != nil
        let isDone = coordinator.sessionStore.calibration?.isTwoAxis == true
        let capturingProgress: Double? = {
            if case let .capturingForward(p) = coordinator.calibrationState { return p }
            return nil
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Schritt 2 · Vorlage (optional)")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if isDone {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }

            Text("Neige den Skischuh ca. 20° nach vorne (Ferse anheben / in die Schaufel drücken). Dadurch trennt SkiAir echte seitliche Schräglage (Carving) sauber von Vor-/Rücklage.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let progress = capturingProgress {
                ProgressView(value: progress)
                    .tint(.accentColor)
            }

            Button {
                coordinator.beginForwardLeanCalibration()
            } label: {
                Text(capturingProgress != nil ? "Messe…" : (isDone ? "Schritt 2 wiederholen" : "Vorlage messen"))
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
            }
            .buttonStyle(.bordered)
            .disabled(!isConnected || !hasStepOne || capturingProgress != nil)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color(uiColor: .secondarySystemGroupedBackground))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.75)
            )
    }
}
