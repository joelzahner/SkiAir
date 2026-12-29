import Foundation

/// Pure-Foundation streaming physics & segmentation engine for SkiAir.
/// Keeps O(1) memory for raw high-frequency samples and emits structured turns, jumps, runs, and 1 Hz telemetry buckets.
final class SkiAnalyticsEngine {
    // MARK: - Nested Types

    private struct TurnCandidate {
        let direction: TurnDirection
        let startTime: Date
        var lastActiveTime: Date
        var belowExitSince: Date?
        var integratedYawDeg: Double = 0
        var peakYawRateDegPerSec: Double = 0
        var peakEdgeAngleDeg: Double = 0
        var sumEdgeAngleDeg: Double = 0
        var peakGForce: Double = 0
        var sumGForce: Double = 0
        var peakRollRateDegPerSec: Double = 0
        var sumChatterSq: Double = 0
        var sampleCount: Int = 0
        var lastSpeedKmh: Double?
    }

    private struct PendingLanding {
        let airStart: Date
        let airtimeSeconds: TimeInterval
        let windowEnd: Date
        var peakLandingG: Double
    }

    private struct AltitudePoint {
        let time: Date
        let altitude: Double
    }

    private struct SampleBucket {
        var secondIndex: Int
        var time: Date
        var signedEdgeAngleDeg: Double
        var peakAbsEdgeAngleDeg: Double
        var gForce: Double
        var speedKmh: Double?
        var altitudeMeters: Double?
    }

    private struct ActiveRunState {
        let runNumber: Int
        var startTime: Date
        var turns: [SkiTurn] = []
        var jumps: [JumpEvent] = []
        var samples: [TelemetrySample] = []
        var currentBucket: SampleBucket?
        var startAltitude: Double?
        var endAltitude: Double?
        var verticalDropMeters: Double = 0
        var lastAltForDrop: Double?
        var distanceMeters: Double = 0
        var maxSpeedKmh: Double?
        var speedSum: Double = 0
        var speedCount: Int = 0
        var peakImpactG: Double = 0
    }

    // MARK: - Public State

    private(set) var liveTelemetry: LiveSkiTelemetry = .empty
    private(set) var isSessionActive: Bool = false

    // MARK: - Session State

    private var sessionId: UUID = UUID()
    private var sessionTitle: String = "Skitag"
    private var sessionStartTime: Date = Date()
    private var wasTwoAxisCalibrated: Bool = false
    private var usedGPS: Bool = false
    private var manuallyPaused: Bool = false

    private var phase: SkiPhase = .idle
    private var completedRuns: [SkiRun] = []
    private var activeRun: ActiveRunState?

    private var totalSkiingDuration: TimeInterval = 0
    private var totalLiftDuration: TimeInterval = 0
    private var totalPausedDuration: TimeInterval = 0

    // MARK: - Signal Processing State

    private var lastMotionTime: Date?
    private var smoothTotalVec: Vector3?
    private var smoothYawStage1Deg: Double = 0
    private var smoothYawStage2Deg: Double = 0
    private var chatterEMA: Double = 0
    private var autoCalibration: SkiBootCalibration?

    private var recentDynamicSamples: [(time: Date, value: Double)] = []
    private var lastDynamicAboveThresholdAt: Date?

    // MARK: - Turn & Jump State

    private var turnCandidate: TurnCandidate?
    private var preRunTurnBuffer: [SkiTurn] = []
    private var preRunSamples: [SampleBucket] = []
    private var preRunBucket: SampleBucket?
    private var recentTurnTimestamps: [Date] = []
    private var lastCompletedTurn: SkiTurn?
    private var lastTurnEndedAt: Date?

    private var airStartTime: Date?
    private var pendingLanding: PendingLanding?
    private var pendingPreRunJumps: [JumpEvent] = []

    // MARK: - Location & Barometer State

    private var lastLocationTime: Date?
    private var lastGPSAltitude: Double?
    private var lastBarometerTime: Date?
    private var lastBarometerAltitude: Double?
    private var latestSpeedKmh: Double?
    private var smoothedSpeedKmh: Double = 0
    private var gpsAltitudeHistory: [AltitudePoint] = []
    private var baroAltitudeHistory: [AltitudePoint] = []

    // MARK: - Constants

    private let enterYawThresholdDeg = 14.0
    private let exitYawThresholdDeg = 10.0
    private let neutralExitHoldSeconds: TimeInterval = 0.65
    private let minTurnDuration: TimeInterval = 0.40
    private let maxTurnDuration: TimeInterval = 12.0
    private let minTurnYawDeg = 25.0
    private let minTurnPeakYawDegPerSec = 22.0
    private let minTurnEdgeDeg = 10.0
    private let fallbackTurnYawDeg = 50.0

    private let airEnterG = 0.38
    private let airExitG = 0.75
    private let minAirtimeSeconds: TimeInterval = 0.25
    private let maxAirtimeSeconds: TimeInterval = 4.0
    private let landingWindowSeconds: TimeInterval = 0.45
    private let minLandingG = 1.55

    private let gpsFreshnessSeconds: TimeInterval = 30.0
    private let altitudeWindowSeconds: TimeInterval = 20.0
    private let preRunBufferSeconds: TimeInterval = 12.0
    private let autoStopIdleSeconds: TimeInterval = 25.0

    // MARK: - Lifecycle

    init() {}

    func startSession(
        startTime: Date = Date(),
        title: String? = nil,
        wasTwoAxisCalibrated: Bool = false
    ) {
        resetAllSignalState()

        sessionId = UUID()
        sessionStartTime = startTime
        sessionTitle = title ?? Self.defaultSessionTitle(for: startTime)
        self.wasTwoAxisCalibrated = wasTwoAxisCalibrated
        usedGPS = false
        manuallyPaused = false
        isSessionActive = true
        phase = .idle

        completedRuns = []
        activeRun = nil
        totalSkiingDuration = 0
        totalLiftDuration = 0
        totalPausedDuration = 0

        updateLiveTelemetry(now: startTime, signedEdge: 0, absEdge: 0, pitch: 0, smoothG: 1.0, rawG: 1.0, worldYawDeg: 0)
    }

    func updateCalibrationFlag(isTwoAxis: Bool) {
        if isTwoAxis {
            wasTwoAxisCalibrated = true
        }
    }

    func setPaused(_ paused: Bool, now: Date = Date()) {
        guard isSessionActive else { return }
        if paused {
            manuallyPaused = true
            turnCandidate = nil
            if activeRun != nil {
                finalizeActiveRun(endTime: now, force: false)
            }
            phase = .paused
        } else {
            manuallyPaused = false
            phase = .idle
            lastMotionTime = now
        }
        refreshAggregateLiveFields(now: now)
    }

    func splitRunManually(now: Date = Date()) {
        guard isSessionActive else { return }
        if let candidate = turnCandidate {
            evaluateAndEmitTurn(candidate, endTime: now)
            turnCandidate = nil
        }
        if activeRun != nil {
            finalizeActiveRun(endTime: now, force: true)
        }
        if !manuallyPaused {
            startNewRun(startTime: now, includePreRunBuffer: false)
            phase = .skiing
        }
        refreshAggregateLiveFields(now: now)
    }

    func finalizeSession(now: Date = Date()) -> SkiSession {
        if let candidate = turnCandidate {
            evaluateAndEmitTurn(candidate, endTime: now)
            turnCandidate = nil
        }
        if let pending = pendingLanding {
            evaluateLanding(pending)
            pendingLanding = nil
        }
        if activeRun != nil {
            finalizeActiveRun(endTime: now, force: true)
        }

        let session = SkiSession(
            id: sessionId,
            title: sessionTitle,
            startTime: sessionStartTime,
            endTime: max(sessionStartTime, now),
            runs: completedRuns,
            totalSkiingDuration: totalSkiingDuration,
            totalLiftDuration: totalLiftDuration,
            totalPausedDuration: totalPausedDuration,
            usedGPS: usedGPS,
            wasTwoAxisCalibrated: wasTwoAxisCalibrated
        )

        isSessionActive = false
        manuallyPaused = false
        phase = .idle
        refreshAggregateLiveFields(now: now)
        return session
    }

    func currentSessionSnapshot(now: Date = Date()) -> SkiSession {
        var snapshotRuns = completedRuns
        if let run = activeRun, (run.turns.count >= 1 || now.timeIntervalSince(run.startTime) >= 5.0) {
            snapshotRuns.append(buildRunRecord(from: run, endTime: now))
        }
        return SkiSession(
            id: sessionId,
            title: sessionTitle,
            startTime: sessionStartTime,
            endTime: max(sessionStartTime, now),
            runs: snapshotRuns,
            totalSkiingDuration: totalSkiingDuration,
            totalLiftDuration: totalLiftDuration,
            totalPausedDuration: totalPausedDuration,
            usedGPS: usedGPS,
            wasTwoAxisCalibrated: wasTwoAxisCalibrated
        )
    }

    // MARK: - Sensor Inputs

    func processMotion(
        _ snapshot: HeadphoneSensorSnapshot,
        calibration: SkiBootCalibration?,
        now: Date = Date()
    ) {
        let dt: TimeInterval
        if let last = lastMotionTime {
            dt = max(0.01, min(0.25, now.timeIntervalSince(last)))
        } else {
            dt = 0.04
        }
        lastMotionTime = now

        if isSessionActive {
            accumulateDuration(dt: dt)
        }

        // 1. Total G-force & chatter
        let rawTotal = snapshot.gravity.adding(snapshot.userAcceleration)
        let rawG = rawTotal.magnitude

        let smoothAlpha = 1.0 - exp(-dt / 0.105) // ~0.32 at 25 Hz
        let smoothedVec: Vector3
        if let prev = smoothTotalVec {
            smoothedVec = Vector3(
                x: prev.x + smoothAlpha * (rawTotal.x - prev.x),
                y: prev.y + smoothAlpha * (rawTotal.y - prev.y),
                z: prev.z + smoothAlpha * (rawTotal.z - prev.z)
            )
        } else {
            smoothedVec = rawTotal
        }
        smoothTotalVec = smoothedVec
        let smoothG = smoothedVec.magnitude

        let chatterResidual = abs(rawG - smoothG)
        let chatterAlpha = 1.0 - exp(-dt / 0.40)
        chatterEMA += chatterAlpha * (chatterResidual - chatterEMA)

        let dynamicDev = abs(rawG - 1.0)
        recentDynamicSamples.append((time: now, value: dynamicDev))
        pruneDynamicSamples(now: now)
        if dynamicDev > 0.25 {
            lastDynamicAboveThresholdAt = now
        }

        // 2. Orientation-invariant world yaw rate & roll rate
        let gHat = snapshot.gravity.normalized
        let worldYawRad = -snapshot.rotationRate.dot(gHat)
        let worldYawDeg = worldYawRad * 180.0 / .pi

        let yawAlpha = 1.0 - exp(-dt / 0.115) // double-EMA ~1.8 Hz effective cutoff
        smoothYawStage1Deg += yawAlpha * (worldYawDeg - smoothYawStage1Deg)
        smoothYawStage2Deg += yawAlpha * (smoothYawStage1Deg - smoothYawStage2Deg)
        let smoothYawDeg = smoothYawStage2Deg

        let yawComponent = gHat.scaled(by: snapshot.rotationRate.dot(gHat))
        let rollRateDeg = snapshot.rotationRate.subtracting(yawComponent).magnitude * 180.0 / .pi

        // 3. Boot-calibrated edge & pitch angles (auto-fallback if uncalibrated)
        let activeCal: SkiBootCalibration?
        if let calibration {
            activeCal = calibration
            if calibration.isTwoAxis {
                wasTwoAxisCalibrated = true
            }
        } else {
            if autoCalibration == nil {
                autoCalibration = SkiBootCalibration.fromNeutralGravity(gHat, at: now)
            }
            activeCal = autoCalibration
        }

        let angles = activeCal?.computeAngles(gravity: snapshot.gravity, worldYawRateDegPerSec: smoothYawDeg)
            ?? (signedEdgeDegrees: 0, absEdgeDegrees: 0, pitchDegrees: 0)

        // 4. Jump / turn / segmentation when session active
        if isSessionActive && !manuallyPaused {
            if var run = activeRun {
                if rawG > run.peakImpactG {
                    run.peakImpactG = rawG
                    activeRun = run
                }
            }

            processJumpDetection(rawG: rawG, now: now)

            if phase != .lift && phase != .paused {
                processTurnDetection(
                    rawYawDeg: worldYawDeg,
                    smoothYawDeg: smoothYawDeg,
                    absEdgeDeg: angles.absEdgeDegrees,
                    smoothG: smoothG,
                    rollRateDeg: rollRateDeg,
                    chatterResidual: chatterResidual,
                    dt: dt,
                    now: now
                )
            } else {
                turnCandidate = nil
            }

            recordTelemetryBucket(
                signedEdgeDeg: angles.signedEdgeDegrees,
                absEdgeDeg: angles.absEdgeDegrees,
                gForce: smoothG,
                now: now
            )

            evaluatePhaseTransitions(now: now)
        } else if isSessionActive && manuallyPaused {
            // Keep preview responsive while paused without accumulating turns.
            turnCandidate = nil
        }

        updateLiveTelemetry(
            now: now,
            signedEdge: angles.signedEdgeDegrees,
            absEdge: angles.absEdgeDegrees,
            pitch: angles.pitchDegrees,
            smoothG: smoothG,
            rawG: rawG,
            worldYawDeg: smoothYawDeg
        )
    }

    func processLocation(
        altitudeMeters: Double,
        speedMps: Double,
        distanceDeltaMeters: Double,
        accuracyMeters: Double,
        now: Date = Date()
    ) {
        let validSpeed = speedMps >= 0 ? speedMps * 3.6 : nil
        if let validSpeed {
            latestSpeedKmh = validSpeed
            smoothedSpeedKmh = smoothedSpeedKmh == 0 ? validSpeed : (0.35 * validSpeed + 0.65 * smoothedSpeedKmh)
        }

        if accuracyMeters >= 0 && accuracyMeters <= 65 {
            usedGPS = true
            lastLocationTime = now
            lastGPSAltitude = altitudeMeters
            gpsAltitudeHistory.append(AltitudePoint(time: now, altitude: altitudeMeters))
            pruneAltitudeHistory(&gpsAltitudeHistory, now: now)
        }

        if isSessionActive && !manuallyPaused {
            if var run = activeRun {
                if distanceDeltaMeters > 0 && distanceDeltaMeters < 200 {
                    run.distanceMeters += distanceDeltaMeters
                }
                if accuracyMeters >= 0 && accuracyMeters <= 40 {
                    if run.startAltitude == nil {
                        run.startAltitude = altitudeMeters
                    }
                    run.endAltitude = altitudeMeters
                    if let prevAlt = run.lastAltForDrop {
                        let drop = prevAlt - altitudeMeters
                        if drop > 0 && drop < 80 {
                            run.verticalDropMeters += drop
                        }
                    }
                    run.lastAltForDrop = altitudeMeters
                }
                if let validSpeed, validSpeed <= 180 {
                    run.maxSpeedKmh = max(run.maxSpeedKmh ?? 0, validSpeed)
                    run.speedSum += validSpeed
                    run.speedCount += 1
                }
                activeRun = run
            }

            evaluatePhaseTransitions(now: now)
        }

        refreshAggregateLiveFields(now: now)
    }

    func processBarometerRelativeAltitude(_ relativeAltitudeMeters: Double, now: Date = Date()) {
        lastBarometerTime = now
        lastBarometerAltitude = relativeAltitudeMeters
        baroAltitudeHistory.append(AltitudePoint(time: now, altitude: relativeAltitudeMeters))
        pruneAltitudeHistory(&baroAltitudeHistory, now: now)

        if isSessionActive && !manuallyPaused && !hasRecentGPS(now: now) {
            if var run = activeRun {
                if let prev = run.lastAltForDrop {
                    let drop = prev - relativeAltitudeMeters
                    if drop > 0 && drop < 40 {
                        run.verticalDropMeters += drop
                    }
                }
                run.lastAltForDrop = relativeAltitudeMeters
                activeRun = run
            }
            evaluatePhaseTransitions(now: now)
        }
    }

    // MARK: - Turn Detection

    private func processTurnDetection(
        rawYawDeg: Double,
        smoothYawDeg: Double,
        absEdgeDeg: Double,
        smoothG: Double,
        rollRateDeg: Double,
        chatterResidual: Double,
        dt: TimeInterval,
        now: Date
    ) {
        if var candidate = turnCandidate {
            let opposingTurn = (candidate.direction == .left && smoothYawDeg <= -exitYawThresholdDeg)
                || (candidate.direction == .right && smoothYawDeg >= exitYawThresholdDeg)

            if opposingTurn {
                evaluateAndEmitTurn(candidate, endTime: candidate.lastActiveTime)
                let newDirection: TurnDirection = smoothYawDeg > 0 ? .left : .right
                var fresh = TurnCandidate(direction: newDirection, startTime: now, lastActiveTime: now)
                accumulate(sampleInto: &fresh, rawYawDeg: rawYawDeg, absEdgeDeg: absEdgeDeg, smoothG: smoothG, rollRateDeg: rollRateDeg, chatterResidual: chatterResidual, dt: dt)
                turnCandidate = fresh
                return
            }

            let inSameDirection = (candidate.direction == .left && smoothYawDeg >= exitYawThresholdDeg)
                || (candidate.direction == .right && smoothYawDeg <= -exitYawThresholdDeg)

            if inSameDirection {
                candidate.belowExitSince = nil
                candidate.lastActiveTime = now
                accumulate(sampleInto: &candidate, rawYawDeg: rawYawDeg, absEdgeDeg: absEdgeDeg, smoothG: smoothG, rollRateDeg: rollRateDeg, chatterResidual: chatterResidual, dt: dt)
                turnCandidate = candidate
            } else {
                // Inside neutral deadband [-10, +10] °/s
                if let since = candidate.belowExitSince {
                    if now.timeIntervalSince(since) >= neutralExitHoldSeconds {
                        evaluateAndEmitTurn(candidate, endTime: candidate.lastActiveTime)
                        turnCandidate = nil
                        return
                    }
                } else {
                    candidate.belowExitSince = now
                }
                accumulate(sampleInto: &candidate, rawYawDeg: rawYawDeg, absEdgeDeg: absEdgeDeg, smoothG: smoothG, rollRateDeg: rollRateDeg, chatterResidual: chatterResidual, dt: dt)
                turnCandidate = candidate
            }

            if let active = turnCandidate, now.timeIntervalSince(active.startTime) > maxTurnDuration {
                evaluateAndEmitTurn(active, endTime: now)
                turnCandidate = nil
            }
        } else if abs(smoothYawDeg) >= enterYawThresholdDeg {
            let direction: TurnDirection = smoothYawDeg > 0 ? .left : .right
            var candidate = TurnCandidate(direction: direction, startTime: now, lastActiveTime: now)
            accumulate(sampleInto: &candidate, rawYawDeg: rawYawDeg, absEdgeDeg: absEdgeDeg, smoothG: smoothG, rollRateDeg: rollRateDeg, chatterResidual: chatterResidual, dt: dt)
            turnCandidate = candidate
        }
    }

    private func accumulate(
        sampleInto candidate: inout TurnCandidate,
        rawYawDeg: Double,
        absEdgeDeg: Double,
        smoothG: Double,
        rollRateDeg: Double,
        chatterResidual: Double,
        dt: TimeInterval
    ) {
        let sameSignYaw = candidate.direction == .left ? max(0, rawYawDeg) : max(0, -rawYawDeg)
        candidate.integratedYawDeg += sameSignYaw * dt
        candidate.peakYawRateDegPerSec = max(candidate.peakYawRateDegPerSec, sameSignYaw)
        candidate.peakEdgeAngleDeg = max(candidate.peakEdgeAngleDeg, absEdgeDeg)
        candidate.sumEdgeAngleDeg += absEdgeDeg
        candidate.peakGForce = max(candidate.peakGForce, smoothG)
        candidate.sumGForce += smoothG
        candidate.peakRollRateDegPerSec = max(candidate.peakRollRateDegPerSec, rollRateDeg)
        candidate.sumChatterSq += chatterResidual * chatterResidual
        candidate.sampleCount += 1
        candidate.lastSpeedKmh = latestSpeedKmh
    }

    private func evaluateAndEmitTurn(_ candidate: TurnCandidate, endTime: Date) {
        let duration = endTime.timeIntervalSince(candidate.startTime)
        guard candidate.sampleCount > 0 else { return }
        guard duration >= minTurnDuration && duration <= maxTurnDuration else { return }
        guard candidate.integratedYawDeg >= minTurnYawDeg else { return }
        guard candidate.peakYawRateDegPerSec >= minTurnPeakYawDegPerSec else { return }
        guard candidate.peakEdgeAngleDeg >= minTurnEdgeDeg || candidate.integratedYawDeg >= fallbackTurnYawDeg else {
            return
        }

        let meanEdge = candidate.sumEdgeAngleDeg / Double(candidate.sampleCount)
        let meanG = candidate.sumGForce / Double(candidate.sampleCount)
        let chatterRMS = sqrt(candidate.sumChatterSq / Double(candidate.sampleCount))
        let carvingScore = computeCarvingScore(
            peakEdgeDeg: candidate.peakEdgeAngleDeg,
            peakGForce: candidate.peakGForce,
            chatterIndex: chatterRMS
        )

        let transition: TimeInterval?
        if let prev = lastCompletedTurn, prev.direction != candidate.direction {
            let delta = candidate.startTime.timeIntervalSince(prev.endTime)
            transition = (0.0...2.5).contains(delta) ? max(0.05, delta) : nil
        } else {
            transition = nil
        }

        let nextIndex = (activeRun?.turns.count ?? preRunTurnBuffer.count) + 1
        let turn = SkiTurn(
            id: UUID(),
            index: nextIndex,
            direction: candidate.direction,
            startTime: candidate.startTime,
            endTime: endTime,
            duration: duration,
            peakEdgeAngleDeg: candidate.peakEdgeAngleDeg,
            meanEdgeAngleDeg: meanEdge,
            peakGForce: candidate.peakGForce,
            meanGForce: meanG,
            yawChangeDeg: candidate.integratedYawDeg,
            peakRollRateDegPerSec: candidate.peakRollRateDegPerSec,
            edgeTransitionSeconds: transition,
            chatterIndex: chatterRMS,
            carvingScore: carvingScore,
            speedKmh: candidate.lastSpeedKmh
        )

        lastCompletedTurn = turn
        lastTurnEndedAt = endTime
        recentTurnTimestamps.append(endTime)
        pruneTurnTimestamps(now: endTime)

        if var run = activeRun, phase == .skiing {
            run.turns.append(turn)
            activeRun = run
        } else {
            preRunTurnBuffer.append(turn)
            prunePreRunBuffers(now: endTime)
        }
    }

    private func computeCarvingScore(peakEdgeDeg: Double, peakGForce: Double, chatterIndex: Double) -> Int {
        let edgeNorm = max(0.0, min(1.0, (peakEdgeDeg - 15.0) / (55.0 - 15.0)))
        let gNorm = max(0.0, min(1.0, (peakGForce - 1.1) / (2.2 - 1.1)))
        let smoothNorm = max(0.0, min(1.0, 1.0 - (chatterIndex / 0.55)))
        let score = (edgeNorm * 0.40 + gNorm * 0.35 + smoothNorm * 0.25) * 100.0
        return max(0, min(100, Int(score.rounded())))
    }

    // MARK: - Jump Detection

    private func processJumpDetection(rawG: Double, now: Date) {
        if var landing = pendingLanding {
            landing.peakLandingG = max(landing.peakLandingG, rawG)
            if now >= landing.windowEnd {
                evaluateLanding(landing)
                pendingLanding = nil
            } else {
                pendingLanding = landing
            }
            return
        }

        if let start = airStartTime {
            if rawG > airExitG {
                let airtime = now.timeIntervalSince(start)
                airStartTime = nil
                if airtime >= minAirtimeSeconds && airtime <= maxAirtimeSeconds {
                    pendingLanding = PendingLanding(
                        airStart: start,
                        airtimeSeconds: airtime,
                        windowEnd: now.addingTimeInterval(landingWindowSeconds),
                        peakLandingG: rawG
                    )
                }
            } else if now.timeIntervalSince(start) > maxAirtimeSeconds {
                airStartTime = nil
            }
        } else if rawG < airEnterG && (phase == .skiing || isDynamicRecently(now: now)) {
            airStartTime = now
        }
    }

    private func evaluateLanding(_ landing: PendingLanding) {
        guard landing.peakLandingG >= minLandingG else { return }
        guard phase == .skiing || isDynamicRecently(now: landing.windowEnd) else { return }

        let jump = JumpEvent(
            id: UUID(),
            timestamp: landing.airStart,
            airtimeSeconds: landing.airtimeSeconds,
            landingGForce: landing.peakLandingG,
            estimatedHeightMeters: JumpEvent.estimatedHeight(airtimeSeconds: landing.airtimeSeconds)
        )

        if var run = activeRun, phase == .skiing {
            run.jumps.append(jump)
            activeRun = run
        } else if phase != .lift {
            pendingPreRunJumps.append(jump)
            pendingPreRunJumps.removeAll { landing.windowEnd.timeIntervalSince($0.timestamp) > preRunBufferSeconds }
        }
    }

    // MARK: - Phase & Run Segmentation

    private func evaluatePhaseTransitions(now: Date) {
        pruneTurnTimestamps(now: now)
        prunePreRunBuffers(now: now)

        let gpsFresh = hasRecentGPS(now: now)
        let netAlt15s: Double? = gpsFresh
            ? netAltitudeChange(in: gpsAltitudeHistory, windowSeconds: 15.0, now: now)
            : netAltitudeChange(in: baroAltitudeHistory, windowSeconds: 15.0, now: now)

        let secondsSinceTurn = lastTurnEndedAt.map { now.timeIntervalSince($0) } ?? .infinity
        let turnsIn8s = recentTurnCount(within: 8.0, now: now)
        let turnsIn10s = recentTurnCount(within: 10.0, now: now)

        if gpsFresh {
            let speed = smoothedSpeedKmh
            switch phase {
            case .idle, .paused:
                let clearDownhill = (netAlt15s ?? 0) <= -6.0 && speed >= 10.0
                let turningFast = speed >= 14.0 && turnsIn8s >= 2 && (netAlt15s ?? 0) <= 3.0
                if clearDownhill || turningFast {
                    startNewRun(startTime: now, includePreRunBuffer: true)
                    phase = .skiing
                } else if (netAlt15s ?? 0) >= 12.0 && turnsIn8s == 0 {
                    preRunTurnBuffer.removeAll()
                    preRunSamples.removeAll()
                    pendingPreRunJumps.removeAll()
                    phase = .lift
                }

            case .lift:
                let clearDownhill = (netAlt15s ?? 0) <= -6.0 && speed >= 10.0
                let turningFast = speed >= 14.0 && turnsIn8s >= 2 && (netAlt15s ?? 0) <= 3.0
                if clearDownhill || turningFast {
                    startNewRun(startTime: now, includePreRunBuffer: true)
                    phase = .skiing
                }

            case .skiing:
                if (netAlt15s ?? 0) >= 12.0 && turnsIn8s == 0 {
                    finalizeActiveRun(endTime: now, force: false)
                    phase = .lift
                } else if speed < 4.0 && secondsSinceTurn >= autoStopIdleSeconds {
                    finalizeActiveRun(endTime: now, force: false)
                    phase = .paused
                }
            }
        } else {
            // IMU-only fallback (with optional barometer lift guard)
            let avgDyn5s = averageDynamicDeviation(within: 5.0, now: now)
            let avgDyn10s = averageDynamicDeviation(within: 10.0, now: now)

            switch phase {
            case .idle, .paused:
                if (netAlt15s ?? 0) >= 12.0 && turnsIn8s == 0 {
                    preRunTurnBuffer.removeAll()
                    preRunSamples.removeAll()
                    pendingPreRunJumps.removeAll()
                    phase = .lift
                } else if turnsIn10s >= 2 || avgDyn5s > 0.25 {
                    startNewRun(startTime: now, includePreRunBuffer: true)
                    phase = .skiing
                }

            case .lift:
                if turnsIn10s >= 2 || ((netAlt15s ?? 0) <= -6.0 && avgDyn5s > 0.18) {
                    startNewRun(startTime: now, includePreRunBuffer: true)
                    phase = .skiing
                }

            case .skiing:
                if (netAlt15s ?? 0) >= 12.0 && turnsIn8s == 0 {
                    finalizeActiveRun(endTime: now, force: false)
                    phase = .lift
                } else if secondsSinceTurn >= autoStopIdleSeconds && avgDyn10s < 0.12 {
                    finalizeActiveRun(endTime: now, force: false)
                    phase = .paused
                }
            }
        }
    }

    private func startNewRun(startTime: Date, includePreRunBuffer: Bool) {
        let nextNumber = completedRuns.count + 1
        var runStart = startTime
        var initialTurns: [SkiTurn] = []
        var initialJumps: [JumpEvent] = []
        var initialSamples: [TelemetrySample] = []

        if includePreRunBuffer {
            prunePreRunBuffers(now: startTime)
            if let earliestTurn = preRunTurnBuffer.first?.startTime, earliestTurn < runStart {
                runStart = earliestTurn
            }
            if let earliestSample = preRunSamples.first?.time, earliestSample < runStart {
                runStart = earliestSample
            }
            initialTurns = preRunTurnBuffer
            initialJumps = pendingPreRunJumps
            initialSamples = preRunSamples.map { bucket in
                TelemetrySample(
                    id: UUID(),
                    elapsedSeconds: max(0, bucket.time.timeIntervalSince(runStart)),
                    signedEdgeAngleDeg: bucket.signedEdgeAngleDeg,
                    peakAbsEdgeAngleDeg: bucket.peakAbsEdgeAngleDeg,
                    gForce: bucket.gForce,
                    speedKmh: bucket.speedKmh,
                    altitudeMeters: bucket.altitudeMeters
                )
            }
        }

        preRunTurnBuffer.removeAll()
        pendingPreRunJumps.removeAll()
        preRunSamples.removeAll()
        preRunBucket = nil

        let currentAlt = hasRecentGPS(now: startTime) ? lastGPSAltitude : lastBarometerAltitude
        var verticalDrop: Double = 0
        if includePreRunBuffer, let firstAlt = initialSamples.first?.altitudeMeters, let lastAlt = currentAlt, firstAlt > lastAlt {
            verticalDrop = firstAlt - lastAlt
        }

        activeRun = ActiveRunState(
            runNumber: nextNumber,
            startTime: runStart,
            turns: initialTurns,
            jumps: initialJumps,
            samples: initialSamples,
            currentBucket: nil,
            startAltitude: initialSamples.first?.altitudeMeters ?? currentAlt,
            endAltitude: currentAlt,
            verticalDropMeters: verticalDrop,
            lastAltForDrop: currentAlt,
            distanceMeters: 0,
            maxSpeedKmh: latestSpeedKmh,
            speedSum: 0,
            speedCount: 0,
            peakImpactG: 0
        )
    }

    private func finalizeActiveRun(endTime: Date, force: Bool) {
        guard var run = activeRun else { return }
        if let bucket = run.currentBucket {
            run.samples.append(
                TelemetrySample(
                    id: UUID(),
                    elapsedSeconds: max(0, bucket.time.timeIntervalSince(run.startTime)),
                    signedEdgeAngleDeg: bucket.signedEdgeAngleDeg,
                    peakAbsEdgeAngleDeg: bucket.peakAbsEdgeAngleDeg,
                    gForce: bucket.gForce,
                    speedKmh: bucket.speedKmh,
                    altitudeMeters: bucket.altitudeMeters
                )
            )
            run.currentBucket = nil
        }

        let duration = max(0, endTime.timeIntervalSince(run.startTime))
        let passesAuto = duration >= 15.0 && (run.verticalDropMeters >= 25.0 || run.turns.count >= 3 || run.distanceMeters >= 150.0)
        let passesForce = run.turns.count >= 1 || duration >= 5.0

        if passesAuto || (force && passesForce) {
            completedRuns.append(buildRunRecord(from: run, endTime: endTime))
        }

        activeRun = nil
        lastCompletedTurn = nil
    }

    private func buildRunRecord(from run: ActiveRunState, endTime: Date) -> SkiRun {
        var samples = run.samples
        if let bucket = run.currentBucket {
            samples.append(
                TelemetrySample(
                    id: UUID(),
                    elapsedSeconds: max(0, bucket.time.timeIntervalSince(run.startTime)),
                    signedEdgeAngleDeg: bucket.signedEdgeAngleDeg,
                    peakAbsEdgeAngleDeg: bucket.peakAbsEdgeAngleDeg,
                    gForce: bucket.gForce,
                    speedKmh: bucket.speedKmh,
                    altitudeMeters: bucket.altitudeMeters
                )
            )
        }

        let avgSpeed = run.speedCount > 0 ? run.speedSum / Double(run.speedCount) : nil
        return SkiRun.build(
            runNumber: run.runNumber,
            startTime: run.startTime,
            endTime: max(run.startTime, endTime),
            turns: run.turns,
            jumps: run.jumps,
            samples: samples,
            verticalDropMeters: run.verticalDropMeters,
            distanceMeters: run.distanceMeters,
            startAltitudeMeters: run.startAltitude,
            endAltitudeMeters: run.endAltitude,
            maxSpeedKmh: run.maxSpeedKmh,
            avgSpeedKmh: avgSpeed,
            peakImpactG: run.peakImpactG
        )
    }

    // MARK: - 1 Hz Telemetry Bucketing

    private func recordTelemetryBucket(
        signedEdgeDeg: Double,
        absEdgeDeg: Double,
        gForce: Double,
        now: Date
    ) {
        let alt = hasRecentGPS(now: now) ? lastGPSAltitude : lastBarometerAltitude
        if var run = activeRun, phase == .skiing {
            let sec = max(0, Int(now.timeIntervalSince(run.startTime)))
            if var bucket = run.currentBucket, bucket.secondIndex == sec {
                if absEdgeDeg >= bucket.peakAbsEdgeAngleDeg {
                    bucket.peakAbsEdgeAngleDeg = absEdgeDeg
                    bucket.signedEdgeAngleDeg = signedEdgeDeg
                }
                bucket.gForce = max(bucket.gForce, gForce)
                bucket.speedKmh = latestSpeedKmh ?? bucket.speedKmh
                bucket.altitudeMeters = alt ?? bucket.altitudeMeters
                run.currentBucket = bucket
            } else {
                if let finished = run.currentBucket {
                    run.samples.append(
                        TelemetrySample(
                            id: UUID(),
                            elapsedSeconds: max(0, finished.time.timeIntervalSince(run.startTime)),
                            signedEdgeAngleDeg: finished.signedEdgeAngleDeg,
                            peakAbsEdgeAngleDeg: finished.peakAbsEdgeAngleDeg,
                            gForce: finished.gForce,
                            speedKmh: finished.speedKmh,
                            altitudeMeters: finished.altitudeMeters
                        )
                    )
                }
                run.currentBucket = SampleBucket(
                    secondIndex: sec,
                    time: now,
                    signedEdgeAngleDeg: signedEdgeDeg,
                    peakAbsEdgeAngleDeg: absEdgeDeg,
                    gForce: gForce,
                    speedKmh: latestSpeedKmh,
                    altitudeMeters: alt
                )
            }
            activeRun = run
        } else if phase != .lift {
            let sec = max(0, Int(now.timeIntervalSince(sessionStartTime)))
            if var bucket = preRunBucket, bucket.secondIndex == sec {
                if absEdgeDeg >= bucket.peakAbsEdgeAngleDeg {
                    bucket.peakAbsEdgeAngleDeg = absEdgeDeg
                    bucket.signedEdgeAngleDeg = signedEdgeDeg
                }
                bucket.gForce = max(bucket.gForce, gForce)
                bucket.speedKmh = latestSpeedKmh ?? bucket.speedKmh
                bucket.altitudeMeters = alt ?? bucket.altitudeMeters
                preRunBucket = bucket
            } else {
                if let finished = preRunBucket {
                    preRunSamples.append(finished)
                }
                preRunBucket = SampleBucket(
                    secondIndex: sec,
                    time: now,
                    signedEdgeAngleDeg: signedEdgeDeg,
                    peakAbsEdgeAngleDeg: absEdgeDeg,
                    gForce: gForce,
                    speedKmh: latestSpeedKmh,
                    altitudeMeters: alt
                )
                prunePreRunBuffers(now: now)
            }
        }
    }

    // MARK: - Helpers

    private func accumulateDuration(dt: TimeInterval) {
        switch phase {
        case .skiing:
            totalSkiingDuration += dt
        case .lift:
            totalLiftDuration += dt
        case .paused:
            totalPausedDuration += dt
        case .idle:
            break
        }
    }

    private func hasRecentGPS(now: Date) -> Bool {
        guard let lastLocationTime else { return false }
        return now.timeIntervalSince(lastLocationTime) <= gpsFreshnessSeconds
    }

    private func netAltitudeChange(in history: [AltitudePoint], windowSeconds: TimeInterval, now: Date) -> Double? {
        guard let latest = history.last else { return nil }
        let cutoff = now.addingTimeInterval(-windowSeconds)
        guard let baseline = history.first(where: { $0.time >= cutoff }) ?? history.first else { return nil }
        let span = latest.time.timeIntervalSince(baseline.time)
        guard span >= 3.0 else { return nil }
        return latest.altitude - baseline.altitude
    }

    private func recentTurnCount(within seconds: TimeInterval, now: Date) -> Int {
        recentTurnTimestamps.reduce(0) { count, date in
            count + (now.timeIntervalSince(date) <= seconds ? 1 : 0)
        }
    }

    private func averageDynamicDeviation(within seconds: TimeInterval, now: Date) -> Double {
        let filtered = recentDynamicSamples.filter { now.timeIntervalSince($0.time) <= seconds }
        guard !filtered.isEmpty else { return 0 }
        return filtered.reduce(0.0) { $0 + $1.value } / Double(filtered.count)
    }

    private func isDynamicRecently(now: Date) -> Bool {
        guard let last = lastDynamicAboveThresholdAt else { return false }
        return now.timeIntervalSince(last) <= 3.0
    }

    private func pruneAltitudeHistory(_ history: inout [AltitudePoint], now: Date) {
        let cutoff = now.addingTimeInterval(-altitudeWindowSeconds)
        history.removeAll { $0.time < cutoff }
    }

    private func pruneDynamicSamples(now: Date) {
        let cutoff = now.addingTimeInterval(-12.0)
        recentDynamicSamples.removeAll { $0.time < cutoff }
    }

    private func pruneTurnTimestamps(now: Date) {
        let cutoff = now.addingTimeInterval(-30.0)
        recentTurnTimestamps.removeAll { $0 < cutoff }
    }

    private func prunePreRunBuffers(now: Date) {
        let cutoff = now.addingTimeInterval(-preRunBufferSeconds)
        preRunTurnBuffer.removeAll { $0.endTime < cutoff }
        preRunSamples.removeAll { $0.time < cutoff }
    }

    private func updateLiveTelemetry(
        now: Date,
        signedEdge: Double,
        absEdge: Double,
        pitch: Double,
        smoothG: Double,
        rawG: Double,
        worldYawDeg: Double
    ) {
        liveTelemetry.signedEdgeAngleDeg = signedEdge
        liveTelemetry.absEdgeAngleDeg = absEdge
        liveTelemetry.pitchDeg = pitch
        liveTelemetry.smoothGForce = smoothG
        liveTelemetry.rawGForce = rawG
        liveTelemetry.worldYawRateDegPerSec = worldYawDeg
        liveTelemetry.chatterIndex = chatterEMA
        refreshAggregateLiveFields(now: now)
    }

    private func refreshAggregateLiveFields(now: Date) {
        let currentTurns = activeRun?.turns ?? []
        let currentLeft = currentTurns.reduce(0) { $0 + ($1.direction == .left ? 1 : 0) }
        let currentRight = currentTurns.reduce(0) { $0 + ($1.direction == .right ? 1 : 0) }
        let currentMaxEdge = max(currentTurns.map(\.peakEdgeAngleDeg).max() ?? 0, activeRun?.samples.map(\.peakAbsEdgeAngleDeg).max() ?? 0)
        let currentMaxG = max(currentTurns.map(\.peakGForce).max() ?? 0, activeRun?.peakImpactG ?? 0)
        let currentVert = activeRun?.verticalDropMeters ?? 0
        let currentJumps = activeRun?.jumps.count ?? 0

        let completedTurns = completedRuns.reduce(0) { $0 + $1.turnCount }
        let completedLeft = completedRuns.reduce(0) { $0 + $1.leftTurnCount }
        let completedRight = completedRuns.reduce(0) { $0 + $1.rightTurnCount }
        let completedVert = completedRuns.reduce(0.0) { $0 + $1.verticalDropMeters }
        let completedMaxEdge = completedRuns.map(\.maxEdgeAngleDeg).max() ?? 0
        let completedMaxG = completedRuns.map(\.maxGForce).max() ?? 0
        let completedJumps = completedRuns.reduce(0) { $0 + $1.jumps.count }
        let completedMaxSpeed = completedRuns.compactMap(\.maxSpeedKmh).max()

        liveTelemetry.phase = isSessionActive ? phase : .idle
        liveTelemetry.currentSpeedKmh = latestSpeedKmh
        liveTelemetry.currentAltitudeMeters = hasRecentGPS(now: now) ? lastGPSAltitude : lastBarometerAltitude
        liveTelemetry.gpsActive = hasRecentGPS(now: now)
        liveTelemetry.sessionElapsed = isSessionActive ? max(0, now.timeIntervalSince(sessionStartTime)) : 0
        liveTelemetry.currentRunNumber = activeRun?.runNumber ?? completedRuns.count
        liveTelemetry.currentRunTurns = currentTurns.count
        liveTelemetry.currentRunLeftTurns = currentLeft
        liveTelemetry.currentRunRightTurns = currentRight
        liveTelemetry.currentRunMaxEdgeDeg = currentMaxEdge
        liveTelemetry.currentRunMaxG = currentMaxG
        liveTelemetry.currentRunVerticalDrop = currentVert
        liveTelemetry.totalRuns = completedRuns.count + (activeRun != nil ? 1 : 0)
        liveTelemetry.totalTurns = completedTurns + currentTurns.count
        liveTelemetry.totalLeftTurns = completedLeft + currentLeft
        liveTelemetry.totalRightTurns = completedRight + currentRight
        liveTelemetry.sessionMaxEdgeDeg = max(completedMaxEdge, currentMaxEdge)
        liveTelemetry.sessionMaxG = max(completedMaxG, currentMaxG)
        liveTelemetry.sessionVerticalDrop = completedVert + currentVert
        liveTelemetry.sessionMaxSpeedKmh = maxOptional(completedMaxSpeed, activeRun?.maxSpeedKmh)
        liveTelemetry.totalJumps = completedJumps + currentJumps
        liveTelemetry.lastTurn = lastCompletedTurn
    }

    private func maxOptional(_ a: Double?, _ b: Double?) -> Double? {
        switch (a, b) {
        case let (.some(x), .some(y)): return max(x, y)
        case let (.some(x), .none): return x
        case let (.none, .some(y)): return y
        case (.none, .none): return nil
        }
    }

    private func resetAllSignalState() {
        lastMotionTime = nil
        smoothTotalVec = nil
        smoothYawStage1Deg = 0
        smoothYawStage2Deg = 0
        chatterEMA = 0
        autoCalibration = nil
        recentDynamicSamples.removeAll()
        lastDynamicAboveThresholdAt = nil
        turnCandidate = nil
        preRunTurnBuffer.removeAll()
        preRunSamples.removeAll()
        preRunBucket = nil
        recentTurnTimestamps.removeAll()
        lastCompletedTurn = nil
        lastTurnEndedAt = nil
        airStartTime = nil
        pendingLanding = nil
        pendingPreRunJumps.removeAll()
        lastLocationTime = nil
        lastGPSAltitude = nil
        lastBarometerTime = nil
        lastBarometerAltitude = nil
        latestSpeedKmh = nil
        smoothedSpeedKmh = 0
        gpsAltitudeHistory.removeAll()
        baroAltitudeHistory.removeAll()
    }

    private static func defaultSessionTitle(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_CH")
        formatter.dateFormat = "d. MMM yyyy"
        return "Skitag · \(formatter.string(from: date))"
    }
}
