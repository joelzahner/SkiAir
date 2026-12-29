import AVFAudio
import Foundation
import os

private final class RenderState: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock<State>(initialState: State())

    struct State {
        var phase: Double = 0.0
        var framesRendered: UInt64 = 0
    }

    func nextSample(increment: Double, amplitude: Float) -> Float {
        lock.withLock { state in
            let sample = Float(sin(state.phase)) * amplitude
            state.phase += increment
            if state.phase >= 2.0 * .pi {
                state.phase -= 2.0 * .pi
            }
            state.framesRendered &+= 1
            return sample
        }
    }

    func currentFrames() -> UInt64 {
        lock.withLock { $0.framesRendered }
    }

    func resetFrames() {
        lock.withLock { $0.framesRendered = 0 }
    }
}

/// Keeps `CMHeadphoneMotionManager` active while the iPhone is locked in a pocket during a recorded ski day.
/// Emits a sub-audible 28 Hz sine wave mixed with other audio so iOS does not suspend the session for silence.
final class BackgroundAudioKeeper {
    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let renderState = RenderState()
    private var watchdogTimer: Timer?
    private var lastObservedFrames: UInt64 = 0
    private var routeObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private(set) var isRunning: Bool = false

    private let frequencyHz: Double = 28.0
    private let amplitude: Float = 0.008 // ~ -42 dBFS sub-audible

    init() {
        registerObservers()
    }

    deinit {
        stop()
        if let routeObserver {
            NotificationCenter.default.removeObserver(routeObserver)
        }
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        renderState.resetFrames()
        lastObservedFrames = 0
        configureAndStartEngine()
        startWatchdog()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        stopWatchdog()
        teardownEngine()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Private

    private func configureAndStartEngine() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            return
        }

        teardownEngine()

        let sampleRate = session.sampleRate > 0 ? session.sampleRate : 44100.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }

        let phaseIncrement = (2.0 * .pi * frequencyHz) / sampleRate
        let amp = amplitude
        let state = renderState

        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for frame in 0..<Int(frameCount) {
                let sample = state.nextSample(increment: phaseIncrement, amplitude: amp)
                for buffer in buffers {
                    if let ptr = buffer.mData?.assumingMemoryBound(to: Float.self) {
                        ptr[frame] = sample
                    }
                }
            }
            return noErr
        }

        sourceNode = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)

        do {
            try engine.start()
        } catch {
            teardownEngine()
        }
    }

    private func teardownEngine() {
        if engine.isRunning {
            engine.stop()
        }
        if let node = sourceNode {
            engine.disconnectNodeOutput(node)
            engine.detach(node)
            sourceNode = nil
        }
    }

    private func startWatchdog() {
        stopWatchdog()
        watchdogTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            guard let self, self.isRunning else { return }
            let current = self.renderState.currentFrames()
            if !self.engine.isRunning || current == self.lastObservedFrames {
                self.configureAndStartEngine()
            }
            self.lastObservedFrames = self.renderState.currentFrames()
        }
    }

    private func stopWatchdog() {
        watchdogTimer?.invalidate()
        watchdogTimer = nil
    }

    private func registerObservers() {
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            guard let self, self.isRunning else { return }
            self.configureAndStartEngine()
        }

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let self, self.isRunning else { return }
            guard let typeRaw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeRaw),
                  type == .ended else {
                return
            }
            self.configureAndStartEngine()
        }
    }
}
