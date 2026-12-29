import Combine
import Foundation
import SwiftUI

enum CalibrationCaptureState: Equatable {
    case idle
    case capturingNeutral(progress: Double)
    case neutralComplete
    case capturingForward(progress: Double)
    case complete(twoAxis: Bool)
    case failed(String)
}

@MainActor
final class SkiRecordingCoordinator: ObservableObject {
    let motionService = HeadphoneMotionService()
    let locationService = LocationAltitudeService()
    let sessionStore = SkiSessionStore()

    @Published private(set) var liveTelemetry: LiveSkiTelemetry = .empty
    @Published private(set) var isRecording: Bool = false
    @Published private(set) var isRecordingPaused: Bool = false
    @Published private(set) var calibrationState: CalibrationCaptureState = .idle
    @Published private(set) var lastSavedSessionID: UUID?
    @Published var useGPS: Bool = true {
        didSet {
            UserDefaults.standard.set(useGPS, forKey: Self.useGPSKey)
            if isRecording && !isRecordingPaused {
                if useGPS {
                    locationService.startTracking(useGPS: true)
                } else {
                    locationService.stopTracking()
                    locationService.startTracking(useGPS: false)
                }
            }
        }
    }
    var keepScreenAwake: Bool {
        get { motionService.keepScreenAwake }
        set { motionService.keepScreenAwake = newValue }
    }

    @Published var keepAliveInBackground: Bool = true {
        didSet {
            UserDefaults.standard.set(keepAliveInBackground, forKey: Self.keepAliveKey)
            if isRecording && !isRecordingPaused {
                motionService.allowBackgroundStreaming = keepAliveInBackground
                if keepAliveInBackground {
                    audioKeeper.start()
                } else {
                    audioKeeper.stop()
                }
            }
        }
    }

    private let engine = SkiAnalyticsEngine()
    private let audioKeeper = BackgroundAudioKeeper()
    private var autosaveTimer: Timer?
    private var lastAutosavedRunCount: Int = 0
    private var cancellables = Set<AnyCancellable>()

    // Calibration sampling state
    private enum PendingCalibrationStep {
        case neutral
        case forwardLean
    }
    private var pendingCalibrationStep: PendingCalibrationStep?
    private var calibrationSamples: [Vector3] = []
    private let requiredCalibrationSamples = 12

    private static let useGPSKey = "ch.joelzahner.skiair.useGPS"
    private static let keepAliveKey = "ch.joelzahner.skiair.keepAliveInBackground"

    init() {
        if UserDefaults.standard.object(forKey: Self.useGPSKey) != nil {
            useGPS = UserDefaults.standard.bool(forKey: Self.useGPSKey)
        }
        if UserDefaults.standard.object(forKey: Self.keepAliveKey) != nil {
            keepAliveInBackground = UserDefaults.standard.bool(forKey: Self.keepAliveKey)
        }

        // Forward nested ObservableObject changes so views always reflect live updates.
        motionService.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        locationService.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        sessionStore.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        wireCallbacks()
    }

    deinit {
        autosaveTimer?.invalidate()
    }

    // MARK: - Scene Lifecycle

    func handleScenePhase(_ phase: ScenePhase) {
        motionService.allowBackgroundStreaming = isRecording && !isRecordingPaused && keepAliveInBackground
        motionService.handleScenePhase(phase)
    }

    // MARK: - Ski Day Recording Controls

    func startSkiDay() {
        guard !isRecording else { return }

        if !motionService.isStreaming {
            motionService.start()
        }

        let twoAxis = sessionStore.calibration?.isTwoAxis ?? false
        engine.startSession(startTime: Date(), wasTwoAxisCalibrated: twoAxis)
        isRecording = true
        isRecordingPaused = false
        lastAutosavedRunCount = 0

        motionService.allowBackgroundStreaming = keepAliveInBackground
        if keepAliveInBackground {
            audioKeeper.start()
        }

        locationService.startTracking(useGPS: useGPS)
        startAutosaveTimer()
        saveDraftNow()
        liveTelemetry = engine.liveTelemetry
    }

    func pauseSkiDay() {
        guard isRecording, !isRecordingPaused else { return }
        isRecordingPaused = true
        engine.setPaused(true, now: Date())
        motionService.allowBackgroundStreaming = false
        audioKeeper.stop()
        locationService.stopTracking()
        stopAutosaveTimer()
        saveDraftNow()
        liveTelemetry = engine.liveTelemetry
    }

    func resumeSkiDay() {
        guard isRecording, isRecordingPaused else { return }
        isRecordingPaused = false
        if !motionService.isStreaming {
            motionService.start()
        }
        engine.setPaused(false, now: Date())
        motionService.allowBackgroundStreaming = keepAliveInBackground
        if keepAliveInBackground {
            audioKeeper.start()
        }
        locationService.startTracking(useGPS: useGPS)
        startAutosaveTimer()
        liveTelemetry = engine.liveTelemetry
    }

    func splitRun() {
        guard isRecording else { return }
        engine.splitRunManually(now: Date())
        saveDraftNow()
        liveTelemetry = engine.liveTelemetry
    }

    func endSkiDay() -> SkiSession? {
        guard isRecording else { return nil }
        let session = engine.finalizeSession(now: Date())
        isRecording = false
        isRecordingPaused = false

        motionService.allowBackgroundStreaming = false
        audioKeeper.stop()
        locationService.stopTracking()
        stopAutosaveTimer()

        if session.runCount > 0 || session.totalTurns > 0 {
            sessionStore.saveSession(session)
            lastSavedSessionID = session.id
        } else {
            sessionStore.clearActiveDraft()
        }

        liveTelemetry = engine.liveTelemetry
        return session
    }

    func currentActiveSessionSnapshot() -> SkiSession? {
        guard isRecording else { return nil }
        return engine.currentSessionSnapshot(now: Date())
    }

    // MARK: - Guided 2-Step Boot Calibration

    func beginNeutralCalibration() {
        guard motionService.connectionState == .connected else {
            calibrationState = .failed("Bitte verbinde zuerst deine AirPods Pro 2.")
            return
        }
        calibrationSamples.removeAll()
        pendingCalibrationStep = .neutral
        calibrationState = .capturingNeutral(progress: 0)
    }

    func beginForwardLeanCalibration() {
        guard motionService.connectionState == .connected else {
            calibrationState = .failed("Bitte verbinde zuerst deine AirPods Pro 2.")
            return
        }
        guard sessionStore.calibration != nil else {
            calibrationState = .failed("Bitte zuerst Schritt 1 (Neutral) abschliessen.")
            return
        }
        calibrationSamples.removeAll()
        pendingCalibrationStep = .forwardLean
        calibrationState = .capturingForward(progress: 0)
    }

    func cancelCalibrationCapture() {
        pendingCalibrationStep = nil
        calibrationSamples.removeAll()
        if let cal = sessionStore.calibration {
            calibrationState = .complete(twoAxis: cal.isTwoAxis)
        } else {
            calibrationState = .idle
        }
    }

    func resetBootCalibration() {
        pendingCalibrationStep = nil
        calibrationSamples.removeAll()
        sessionStore.resetCalibration()
        calibrationState = .idle
    }

    // MARK: - Private

    private func wireCallbacks() {
        motionService.onSnapshotDelivered = { [weak self] snapshot in
            guard let self else { return }
            self.handleMotionSnapshot(snapshot)
        }

        locationService.onLocationUpdate = { [weak self] alt, speedMps, delta, accuracy in
            guard let self else { return }
            self.engine.processLocation(
                altitudeMeters: alt,
                speedMps: speedMps,
                distanceDeltaMeters: delta,
                accuracyMeters: accuracy,
                now: Date()
            )
            self.liveTelemetry = self.engine.liveTelemetry
        }

        locationService.onBarometerUpdate = { [weak self] relAlt in
            guard let self else { return }
            self.engine.processBarometerRelativeAltitude(relAlt, now: Date())
            self.liveTelemetry = self.engine.liveTelemetry
        }
    }

    private func handleMotionSnapshot(_ snapshot: HeadphoneSensorSnapshot) {
        if let step = pendingCalibrationStep {
            calibrationSamples.append(snapshot.gravity)
            let progress = min(1.0, Double(calibrationSamples.count) / Double(requiredCalibrationSamples))
            switch step {
            case .neutral:
                calibrationState = .capturingNeutral(progress: progress)
            case .forwardLean:
                calibrationState = .capturingForward(progress: progress)
            }

            if calibrationSamples.count >= requiredCalibrationSamples {
                finalizeCalibrationStep(step)
            }
        }

        engine.processMotion(snapshot, calibration: sessionStore.calibration, now: Date())
        let updated = engine.liveTelemetry
        liveTelemetry = updated

        if isRecording && updated.totalRuns > lastAutosavedRunCount {
            lastAutosavedRunCount = updated.totalRuns
            saveDraftNow()
        }
    }

    private func finalizeCalibrationStep(_ step: PendingCalibrationStep) {
        let count = Double(calibrationSamples.count)
        let avg = Vector3(
            x: calibrationSamples.reduce(0.0) { $0 + $1.x } / count,
            y: calibrationSamples.reduce(0.0) { $0 + $1.y } / count,
            z: calibrationSamples.reduce(0.0) { $0 + $1.z } / count
        )
        calibrationSamples.removeAll()
        pendingCalibrationStep = nil

        switch step {
        case .neutral:
            if let cal = SkiBootCalibration.fromNeutralGravity(avg, at: Date()) {
                sessionStore.calibration = cal
                calibrationState = .neutralComplete
            } else {
                calibrationState = .failed("Signal zu schwach. Halte den Skischuh kurz ruhig und versuche es erneut.")
            }

        case .forwardLean:
            guard let base = sessionStore.calibration else {
                calibrationState = .failed("Basis-Kalibrierung fehlt.")
                return
            }
            if let twoAxis = base.withForwardLeanGravity(avg, at: Date()) {
                sessionStore.calibration = twoAxis
                engine.updateCalibrationFlag(isTwoAxis: true)
                calibrationState = .complete(twoAxis: true)
            } else {
                calibrationState = .failed("Zu wenig Vorlage erkannt. Neige den Skischuh ca. 20° nach vorne und wiederhole Schritt 2.")
            }
        }
    }

    private func startAutosaveTimer() {
        stopAutosaveTimer()
        autosaveTimer = Timer.scheduledTimer(withTimeInterval: 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.saveDraftNow()
            }
        }
    }

    private func stopAutosaveTimer() {
        autosaveTimer?.invalidate()
        autosaveTimer = nil
    }

    private func saveDraftNow() {
        guard isRecording else { return }
        let snapshot = engine.currentSessionSnapshot(now: Date())
        if snapshot.runCount > 0 || snapshot.totalTurns > 0 {
            sessionStore.saveActiveDraft(snapshot)
        }
    }
}
