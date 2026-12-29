import AVFAudio
import CoreMotion
import Foundation
import SwiftUI
import UIKit

/// Thread-safe bridge owning CoreMotion managers and serializing attitude math off the main thread.
private final class MotionBridge: NSObject, CMHeadphoneMotionManagerDelegate, @unchecked Sendable {
    private let motionManager = CMHeadphoneMotionManager()
    private let serialQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "ch.joelzahner.skiair.motion"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInteractive
        return queue
    }()

    // Accessed exclusively on `serialQueue`.
    private var referenceAttitude: CMAttitude?
    private var latestAttitude: CMAttitude?
    private var activityManager: AnyObject?

    var onSnapshot: (@Sendable (HeadphoneSensorSnapshot) -> Void)?
    var onConnectionChanged: (@Sendable (Bool) -> Void)?
    var onActivityChanged: (@Sendable (HeadphoneActivityState) -> Void)?
    var onError: (@Sendable (String) -> Void)?

    override init() {
        super.init()
        motionManager.delegate = self
    }

    var isDeviceMotionAvailable: Bool {
        motionManager.isDeviceMotionAvailable
    }

    func startStreaming() {
        serialQueue.addOperation { [weak self] in
            guard let self else { return }
            self.stopPassiveConnectionUpdatesInternal()

            guard self.motionManager.isDeviceMotionAvailable else { return }
            if !self.motionManager.isDeviceMotionActive {
                self.motionManager.startDeviceMotionUpdates(to: self.serialQueue) { [weak self] motion, error in
                    guard let self else { return }
                    if let error {
                        self.onError?(error.localizedDescription)
                        return
                    }
                    guard let motion else { return }
                    self.handleMotion(motion)
                }
            }

            if #available(iOS 18.0, *) {
                let manager: CMHeadphoneActivityManager
                if let existing = self.activityManager as? CMHeadphoneActivityManager {
                    manager = existing
                } else {
                    manager = CMHeadphoneActivityManager()
                    self.activityManager = manager
                }

                if manager.isActivityAvailable && !manager.isActivityActive {
                    manager.startActivityUpdates(to: self.serialQueue) { [weak self] activity, error in
                        guard let self else { return }
                        if let error {
                            self.onError?(error.localizedDescription)
                            return
                        }
                        guard let activity else { return }
                        let state: HeadphoneActivityState
                        if activity.running {
                            state = .running
                        } else if activity.walking {
                            state = .walking
                        } else if activity.stationary {
                            state = .stationary
                        } else if activity.unknown {
                            state = .unknown
                        } else {
                            state = .moving
                        }
                        self.onActivityChanged?(state)
                    }
                }
            }
        }
    }

    func stopStreaming(enablePassiveStatus: Bool) {
        serialQueue.addOperation { [weak self] in
            guard let self else { return }
            if self.motionManager.isDeviceMotionActive {
                self.motionManager.stopDeviceMotionUpdates()
            }
            if #available(iOS 18.0, *) {
                if let manager = self.activityManager as? CMHeadphoneActivityManager, manager.isActivityActive {
                    manager.stopActivityUpdates()
                }
            }
            if enablePassiveStatus {
                self.startPassiveConnectionUpdatesInternal()
            } else {
                self.stopPassiveConnectionUpdatesInternal()
            }
        }
    }

    func calibrate(completion: @escaping @Sendable (Bool) -> Void) {
        serialQueue.addOperation { [weak self] in
            guard let self,
                  let latest = self.latestAttitude,
                  let copy = latest.copy() as? CMAttitude else {
                completion(false)
                return
            }
            self.referenceAttitude = copy
            completion(true)
        }
    }

    func resetCalibration(completion: @escaping @Sendable () -> Void) {
        serialQueue.addOperation { [weak self] in
            self?.referenceAttitude = nil
            completion()
        }
    }

    func shutdown() {
        motionManager.delegate = nil
        if motionManager.isDeviceMotionActive {
            motionManager.stopDeviceMotionUpdates()
        }
        if #available(iOS 18.0, *) {
            if motionManager.isConnectionStatusActive {
                motionManager.stopConnectionStatusUpdates()
            }
            if let manager = activityManager as? CMHeadphoneActivityManager, manager.isActivityActive {
                manager.stopActivityUpdates()
            }
        }
        serialQueue.cancelAllOperations()
    }

    private func startPassiveConnectionUpdatesInternal() {
        if #available(iOS 18.0, *) {
            guard motionManager.isDeviceMotionAvailable else { return }
            if !motionManager.isConnectionStatusActive {
                motionManager.startConnectionStatusUpdates()
            }
        }
    }

    private func stopPassiveConnectionUpdatesInternal() {
        if #available(iOS 18.0, *) {
            if motionManager.isConnectionStatusActive {
                motionManager.stopConnectionStatusUpdates()
            }
        }
    }

    private func handleMotion(_ motion: CMDeviceMotion) {
        // Always copy CMAttitude before applying multiply(byInverseOf:) so CoreMotion's sample is never mutated.
        guard let rawAttitude = motion.attitude.copy() as? CMAttitude else { return }
        latestAttitude = rawAttitude

        guard let displayAttitude = rawAttitude.copy() as? CMAttitude else { return }
        if let referenceAttitude {
            displayAttitude.multiply(byInverseOf: referenceAttitude)
        }

        let location: ActiveEarbud
        switch motion.sensorLocation {
        case .headphoneLeft:
            location = .left
        case .headphoneRight:
            location = .right
        case .default:
            location = .defaultLocation
        @unknown default:
            location = .defaultLocation
        }

        let q = displayAttitude.quaternion
        let snapshot = HeadphoneSensorSnapshot(
            attitude: EulerAngles(
                pitch: displayAttitude.pitch,
                roll: displayAttitude.roll,
                yaw: displayAttitude.yaw
            ),
            quaternion: QuaternionData(x: q.x, y: q.y, z: q.z, w: q.w),
            rotationRate: Vector3(
                x: motion.rotationRate.x,
                y: motion.rotationRate.y,
                z: motion.rotationRate.z
            ),
            userAcceleration: Vector3(
                x: motion.userAcceleration.x,
                y: motion.userAcceleration.y,
                z: motion.userAcceleration.z
            ),
            gravity: Vector3(
                x: motion.gravity.x,
                y: motion.gravity.y,
                z: motion.gravity.z
            ),
            sensorLocation: location,
            timestamp: motion.timestamp
        )

        onSnapshot?(snapshot)
    }

    // MARK: - CMHeadphoneMotionManagerDelegate

    func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        onConnectionChanged?(true)
    }

    func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        onConnectionChanged?(false)
    }
}

@MainActor
final class HeadphoneMotionService: ObservableObject {
    @Published private(set) var snapshot: HeadphoneSensorSnapshot = .empty
    @Published private(set) var connectionState: ConnectionState = .waitingForHeadphones
    @Published private(set) var connectedDeviceName: String?
    @Published private(set) var sampleRateHz: Double = 0
    @Published private(set) var sampleCount: Int = 0
    @Published private(set) var isCalibrated: Bool = false
    @Published private(set) var isStreaming: Bool = false
    @Published var keepScreenAwake: Bool = true {
        didSet {
            updateIdleTimer()
        }
    }
    @Published private(set) var activityState: HeadphoneActivityState = .unavailable
    @Published private(set) var lastErrorMessage: String?

    var onSnapshotDelivered: ((HeadphoneSensorSnapshot) -> Void)?
    var allowBackgroundStreaming: Bool = false

    private let bridge = MotionBridge()
    private var routeObserver: NSObjectProtocol?
    private var watchdogTimer: Timer?
    private var recentTimestamps: [TimeInterval] = []
    private var lastSampleWallDate: Date?
    private var wantsStreaming: Bool = true
    private var isInForeground: Bool = true

    private static let maxRateSamples = 25
    private static let staleTimeoutSeconds: TimeInterval = 2.5

    init() {
        configureBridgeCallbacks()
        observeAudioRouteChanges()
        refreshAudioRoute()

        if !bridge.isDeviceMotionAvailable {
            connectionState = .unsupported
        } else if isAuthorizationDenied() {
            connectionState = .permissionDenied
        } else {
            connectionState = .waitingForHeadphones
        }
    }

    deinit {
        bridge.shutdown()
        if let routeObserver {
            NotificationCenter.default.removeObserver(routeObserver)
        }
        watchdogTimer?.invalidate()
        DispatchQueue.main.async {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    func start() {
        wantsStreaming = true
        lastErrorMessage = nil

        guard bridge.isDeviceMotionAvailable else {
            connectionState = .unsupported
            isStreaming = false
            updateIdleTimer()
            return
        }

        if isAuthorizationDenied() {
            connectionState = .permissionDenied
            isStreaming = false
            updateIdleTimer()
            return
        }

        isStreaming = true
        if connectionState != .connected {
            connectionState = .waitingForHeadphones
        }
        refreshAudioRoute()
        bridge.startStreaming()
        startWatchdog()
        updateIdleTimer()
    }

    func pause() {
        wantsStreaming = false
        isStreaming = false
        stopWatchdog()
        recentTimestamps.removeAll()
        sampleRateHz = 0
        lastSampleWallDate = nil
        bridge.stopStreaming(enablePassiveStatus: isInForeground)

        if bridge.isDeviceMotionAvailable && !isAuthorizationDenied() {
            connectionState = .paused
        }
        updateIdleTimer()
    }

    func toggleStreaming() {
        if isStreaming {
            pause()
        } else {
            start()
        }
    }

    func calibrate() {
        bridge.calibrate { [weak self] didCalibrate in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if didCalibrate {
                    self.isCalibrated = true
                }
            }
        }
    }

    func resetCalibration() {
        bridge.resetCalibration { [weak self] in
            Task { @MainActor [weak self] in
                self?.isCalibrated = false
            }
        }
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            isInForeground = true
            refreshAudioRoute()
            if !bridge.isDeviceMotionAvailable {
                connectionState = .unsupported
                isStreaming = false
            } else if isAuthorizationDenied() {
                connectionState = .permissionDenied
                isStreaming = false
            } else if wantsStreaming {
                start()
            } else {
                connectionState = .paused
                bridge.stopStreaming(enablePassiveStatus: true)
            }
            updateIdleTimer()

        case .background:
            isInForeground = false
            if !allowBackgroundStreaming {
                isStreaming = false
                stopWatchdog()
                recentTimestamps.removeAll()
                sampleRateHz = 0
                lastSampleWallDate = nil
                bridge.stopStreaming(enablePassiveStatus: false)
            }
            updateIdleTimer()

        case .inactive:
            break

        @unknown default:
            break
        }
    }

    func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - Private

    private func configureBridgeCallbacks() {
        bridge.onSnapshot = { [weak self] snapshot in
            Task { @MainActor [weak self] in
                self?.ingestSnapshot(snapshot)
            }
        }

        bridge.onConnectionChanged = { [weak self] connected in
            Task { @MainActor [weak self] in
                self?.handleConnectionChange(connected)
            }
        }

        bridge.onActivityChanged = { [weak self] state in
            Task { @MainActor [weak self] in
                self?.activityState = state
            }
        }

        bridge.onError = { [weak self] message in
            Task { @MainActor [weak self] in
                self?.handleError(message)
            }
        }
    }

    private func ingestSnapshot(_ newSnapshot: HeadphoneSensorSnapshot) {
        guard isStreaming else { return }

        snapshot = newSnapshot
        sampleCount += 1
        lastSampleWallDate = Date()
        lastErrorMessage = nil

        if connectionState != .connected {
            connectionState = .connected
        }

        if let previous = recentTimestamps.last {
            let delta = newSnapshot.timestamp - previous
            if delta <= 0 || delta > 1.5 {
                recentTimestamps.removeAll()
            }
        }

        recentTimestamps.append(newSnapshot.timestamp)
        if recentTimestamps.count > Self.maxRateSamples {
            recentTimestamps.removeFirst(recentTimestamps.count - Self.maxRateSamples)
        }

        if recentTimestamps.count >= 2,
           let first = recentTimestamps.first,
           let last = recentTimestamps.last,
           last > first {
            sampleRateHz = Double(recentTimestamps.count - 1) / (last - first)
        }

        onSnapshotDelivered?(newSnapshot)
    }

    private func handleConnectionChange(_ connected: Bool) {
        refreshAudioRoute()

        if !connected {
            recentTimestamps.removeAll()
            sampleRateHz = 0
            lastSampleWallDate = nil
            activityState = .unavailable
            if isStreaming {
                connectionState = .waitingForHeadphones
            }
        } else if isStreaming && connectionState == .waitingForHeadphones {
            // Stay waiting until first motion sample arrives or watchdog updates.
            lastSampleWallDate = Date()
        }
    }

    private func handleError(_ message: String) {
        if isAuthorizationDenied() {
            isStreaming = false
            stopWatchdog()
            bridge.stopStreaming(enablePassiveStatus: false)
            connectionState = .permissionDenied
            lastErrorMessage = nil
            updateIdleTimer()
            return
        }
        lastErrorMessage = message
    }

    private func isAuthorizationDenied() -> Bool {
        let status = CMHeadphoneMotionManager.authorizationStatus()
        return status == .denied || status == .restricted
    }

    private func observeAudioRouteChanges() {
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAudioRoute()
            }
        }
    }

    private func refreshAudioRoute() {
        // Passive inspection only: never call setActive(true) so ongoing audio playback is untouched.
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let bluetoothPorts: Set<AVAudioSession.Port> = [
            .bluetoothA2DP,
            .bluetoothHFP,
            .bluetoothLE
        ]
        connectedDeviceName = outputs.first(where: { bluetoothPorts.contains($0.portType) })?.portName
    }

    private func startWatchdog() {
        stopWatchdog()
        watchdogTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkForStaleStream()
            }
        }
    }

    private func stopWatchdog() {
        watchdogTimer?.invalidate()
        watchdogTimer = nil
    }

    private func checkForStaleStream() {
        guard isStreaming, connectionState == .connected else { return }
        guard let lastDate = lastSampleWallDate else { return }

        if Date().timeIntervalSince(lastDate) > Self.staleTimeoutSeconds {
            recentTimestamps.removeAll()
            sampleRateHz = 0
            lastSampleWallDate = nil
            connectionState = .waitingForHeadphones
        }
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = isStreaming && keepScreenAwake && isInForeground
    }
}
