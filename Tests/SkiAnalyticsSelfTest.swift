import Foundation

// MARK: - Minimal Test Harness

var passedChecks = 0

func expect(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    if !condition() {
        fputs("❌ FAIL [line \(line)]: \(message)\n", stderr)
        exit(1)
    }
    passedChecks += 1
}

func expectClose(_ actual: Double, _ expected: Double, tolerance: Double, _ message: String, line: Int = #line) {
    expect(abs(actual - expected) <= tolerance, "\(message) (actual=\(actual), expected=\(expected), tol=\(tolerance))", line: line)
}

// MARK: - 3D Rotation Helpers

struct Mat3 {
    let m: [[Double]]

    func apply(_ v: Vector3) -> Vector3 {
        Vector3(
            x: m[0][0] * v.x + m[0][1] * v.y + m[0][2] * v.z,
            y: m[1][0] * v.x + m[1][1] * v.y + m[1][2] * v.z,
            z: m[2][0] * v.x + m[2][1] * v.y + m[2][2] * v.z
        )
    }

    static func mul(_ a: Mat3, _ b: Mat3) -> Mat3 {
        var out = Array(repeating: Array(repeating: 0.0, count: 3), count: 3)
        for i in 0..<3 {
            for j in 0..<3 {
                out[i][j] = a.m[i][0] * b.m[0][j] + a.m[i][1] * b.m[1][j] + a.m[i][2] * b.m[2][j]
            }
        }
        return Mat3(m: out)
    }

    static func rotX(_ deg: Double) -> Mat3 {
        let r = deg * .pi / 180.0
        return Mat3(m: [[1, 0, 0], [0, cos(r), -sin(r)], [0, sin(r), cos(r)]])
    }

    static func rotY(_ deg: Double) -> Mat3 {
        let r = deg * .pi / 180.0
        return Mat3(m: [[cos(r), 0, sin(r)], [0, 1, 0], [-sin(r), 0, cos(r)]])
    }

    static func rotZ(_ deg: Double) -> Mat3 {
        let r = deg * .pi / 180.0
        return Mat3(m: [[cos(r), -sin(r), 0], [sin(r), cos(r), 0], [0, 0, 1]])
    }
}

func makeSnapshot(
    rot: Mat3,
    edgeDeg: Double,
    pitchDeg: Double,
    yawRateDegPerSec: Double,
    totalG: Double,
    timestamp: TimeInterval
) -> HeadphoneSensorSnapshot {
    let e = edgeDeg * .pi / 180.0
    let p = pitchDeg * .pi / 180.0
    // Gravity vector in boot coordinates (+X right, +Y forward, +Z up):
    let gBoot = Vector3(x: sin(e) * cos(p), y: sin(p), z: -cos(e) * cos(p)).normalized
    let extraG = totalG - 1.0
    let uBoot = gBoot.scaled(by: extraG)
    // World yaw around +Z (+ = turning left, - = turning right)
    let wBoot = Vector3(x: 0, y: 0, z: yawRateDegPerSec * .pi / 180.0)

    return HeadphoneSensorSnapshot(
        attitude: .zero,
        quaternion: .identity,
        rotationRate: rot.apply(wBoot),
        userAcceleration: rot.apply(uBoot),
        gravity: rot.apply(gBoot),
        sensorLocation: .left,
        timestamp: timestamp
    )
}

@main
enum SelfTestMain {
    static func main() {
// Arbitrary skewed + inverted mounting matrix
let mountRot = Mat3.mul(Mat3.rotZ(137), Mat3.mul(Mat3.rotX(148), Mat3.rotY(-43)))

// 1. Calibration + 2-axis edge vs pitch separation under arbitrary inverted mounting
do {
    let gNeutral = mountRot.apply(Vector3(x: 0, y: 0, z: -1))
    let gLean = mountRot.apply(Vector3(x: 0, y: sin(20.0 * .pi / 180.0), z: -cos(20.0 * .pi / 180.0)))
    let cal1 = SkiBootCalibration.fromNeutralGravity(gNeutral)
    expect(cal1 != nil, "Neutral calibration succeeds")
    let cal2 = cal1!.withForwardLeanGravity(gLean)
    expect(cal2 != nil && cal2!.isTwoAxis, "2-axis calibration succeeds")

    let gRight45 = mountRot.apply(Vector3(x: sin(45.0 * .pi / 180.0), y: 0, z: -cos(45.0 * .pi / 180.0)))
    let rightAngles = cal2!.computeAngles(gravity: gRight45, worldYawRateDegPerSec: 0)
    expectClose(rightAngles.signedEdgeDegrees, 45.0, tolerance: 0.5, "+45° right edge")

    let gLeft45 = mountRot.apply(Vector3(x: -sin(45.0 * .pi / 180.0), y: 0, z: -cos(45.0 * .pi / 180.0)))
    let leftAngles = cal2!.computeAngles(gravity: gLeft45, worldYawRateDegPerSec: 0)
    expectClose(leftAngles.signedEdgeDegrees, -45.0, tolerance: 0.5, "-45° left edge")

    let pitchAngles = cal2!.computeAngles(gravity: gLean, worldYawRateDegPerSec: 0)
    expectClose(pitchAngles.absEdgeDegrees, 0.0, tolerance: 0.5, "Pure 20° forward pitch produces ~0° edge")
    expectClose(pitchAngles.pitchDegrees, 20.0, tolerance: 0.5, "Pure 20° forward pitch reads +20° pitch")
    print("✓ Test 1 passed: 2-axis boot calibration (inverted 3D mount)")
}

let testCal: SkiBootCalibration = {
    let g0 = mountRot.apply(Vector3(x: 0, y: 0, z: -1))
    let gLean = mountRot.apply(Vector3(x: 0, y: sin(20.0 * .pi / 180.0), z: -cos(20.0 * .pi / 180.0)))
    return SkiBootCalibration.fromNeutralGravity(g0)!.withForwardLeanGravity(gLean)!
}()

// 2. Orientation-invariant world yaw rate sign
do {
    let g = mountRot.apply(Vector3(x: 0, y: 0, z: -1)).normalized
    let wLeft = mountRot.apply(Vector3(x: 0, y: 0, z: 1.0))
    let wRight = mountRot.apply(Vector3(x: 0, y: 0, z: -1.0))
    expectClose(-wLeft.dot(g), 1.0, tolerance: 1e-6, "Left turn world yaw rate is positive")
    expectClose(-wRight.dot(g), -1.0, tolerance: 1e-6, "Right turn world yaw rate is negative")
    print("✓ Test 2 passed: Orientation-invariant world yaw rate")
}

// 3. Total G-force checks
do {
    let gStat = Vector3(x: 0, y: 0, z: -1).adding(.zero).magnitude
    let gFree = Vector3(x: 0, y: 0, z: -1).adding(Vector3(x: 0, y: 0, z: 1)).magnitude
    let gLoad = Vector3(x: 0, y: 0, z: -1).adding(Vector3(x: 0, y: 0, z: -1)).magnitude
    expectClose(gStat, 1.0, tolerance: 1e-6, "Stationary G == 1.0")
    expectClose(gFree, 0.0, tolerance: 1e-6, "Freefall G == 0.0")
    expectClose(gLoad, 2.0, tolerance: 1e-6, "2g load == 2.0")
    print("✓ Test 3 passed: Total G-force physics")
}

// Helper to feed alternating turns
func feedTurns(
    engine: SkiAnalyticsEngine,
    cal: SkiBootCalibration,
    startTime: Date,
    tOffset: inout TimeInterval,
    count: Int,
    turnDuration: TimeInterval = 2.4,
    edgePeak: Double = 42.0,
    yawPeak: Double = 45.0,
    gPeak: Double = 1.65,
    feedGPSAtAlt: ((TimeInterval) -> (Double, Double, Double))? = nil
) {
    let dt = 0.04
    var lastGPSSecond = -1
    for i in 0..<count {
        let dirSign = (i % 2 == 0) ? 1.0 : -1.0 // even = Left (+yaw, -edge), odd = Right (-yaw, +edge)
        let steps = Int(turnDuration / dt)
        for s in 0..<steps {
            let phase = Double(s) / Double(steps)
            let wave = sin(phase * .pi)
            let snap = makeSnapshot(
                rot: mountRot,
                edgeDeg: -dirSign * edgePeak * wave,
                pitchDeg: 5.0,
                yawRateDegPerSec: dirSign * yawPeak * wave,
                totalG: 1.0 + (gPeak - 1.0) * wave,
                timestamp: tOffset
            )
            let now = startTime.addingTimeInterval(tOffset)
            engine.processMotion(snap, calibration: cal, now: now)
            if let gps = feedGPSAtAlt {
                let sec = Int(tOffset)
                if sec > lastGPSSecond {
                    lastGPSSecond = sec
                    let (alt, speed, delta) = gps(tOffset)
                    engine.processLocation(altitudeMeters: alt, speedMps: speed, distanceDeltaMeters: delta, accuracyMeters: 5.0, now: now)
                }
            }
            tOffset += dt
        }
        // Brief transition between turns
        for _ in 0..<6 {
            let snap = makeSnapshot(rot: mountRot, edgeDeg: 0, pitchDeg: 5.0, yawRateDegPerSec: 0, totalG: 1.0, timestamp: tOffset)
            engine.processMotion(snap, calibration: cal, now: startTime.addingTimeInterval(tOffset))
            tOffset += dt
        }
    }
    // Neutral tail to close final turn
    for _ in 0..<25 {
        let snap = makeSnapshot(rot: mountRot, edgeDeg: 0, pitchDeg: 5.0, yawRateDegPerSec: 0, totalG: 1.0, timestamp: tOffset)
        engine.processMotion(snap, calibration: cal, now: startTime.addingTimeInterval(tOffset))
        tOffset += dt
    }
}

// 4. Synthetic 6-turn run (3 L, 3 R)
do {
    let engine = SkiAnalyticsEngine()
    let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    var t: TimeInterval = 0
    engine.startSession(startTime: t0, title: "Test 6 Kurven", wasTwoAxisCalibrated: true)
    feedTurns(engine: engine, cal: testCal, startTime: t0, tOffset: &t, count: 6)
    let session = engine.finalizeSession(now: t0.addingTimeInterval(t))

    expect(session.runCount == 1, "6-turn test yields 1 run (got \(session.runCount))")
    expect(session.totalTurns == 6, "6-turn test detects 6 turns (got \(session.totalTurns))")
    expect(session.leftTurnCount == 3 && session.rightTurnCount == 3, "Balanced 3L / 3R (got \(session.leftTurnCount)L / \(session.rightTurnCount)R)")
    expect((session.symmetryPercent ?? 0) >= 90, "Symmetry >= 90% (got \(session.symmetryPercent ?? 0))")
    expect(session.maxEdgeAngleDeg >= 38.0, "Max edge >= 38° (got \(session.maxEdgeAngleDeg))")
    expect(session.maxGForce >= 1.45, "Max G >= 1.45g (got \(session.maxGForce))")
    expect(session.avgCarvingScore >= 50, "Carving score >= 50 (got \(session.avgCarvingScore))")
    print("✓ Test 4 passed: 6-turn carving run (3L/3R, symmetry=\(session.symmetryPercent ?? 0)%, maxEdge=\(String(format: "%.1f", session.maxEdgeAngleDeg))°, score=\(session.avgCarvingScore))")
}

// 5. Chairlift immunity
do {
    let engine = SkiAnalyticsEngine()
    let t0 = Date(timeIntervalSince1970: 1_700_001_000)
    let dt = 0.04
    engine.startSession(startTime: t0, title: "Lift Test", wasTwoAxisCalibrated: true)

    var lastGPS = -1
    var t: TimeInterval = 0
    while t < 120.0 {
        let now = t0.addingTimeInterval(t)
        let swayYaw = 5.0 * sin(t * 0.8)
        let swayEdge = 6.0 * sin(t * 0.8)
        let snap = makeSnapshot(rot: mountRot, edgeDeg: swayEdge, pitchDeg: 0, yawRateDegPerSec: swayYaw, totalG: 1.0, timestamp: t)
        engine.processMotion(snap, calibration: testCal, now: now)
        if Int(t) > lastGPS {
            lastGPS = Int(t)
            let alt = 1500.0 + (t / 120.0) * 300.0
            engine.processLocation(altitudeMeters: alt, speedMps: 3.5, distanceDeltaMeters: 3.5, accuracyMeters: 5.0, now: now)
        }
        t += dt
    }
    let session = engine.finalizeSession(now: t0.addingTimeInterval(t))
    expect(session.runCount == 0, "Chairlift yields 0 runs (got \(session.runCount))")
    expect(session.totalTurns == 0, "Chairlift yields 0 turns (got \(session.totalTurns))")
    print("✓ Test 5 passed: Chairlift immunity (0 runs, 0 turns)")
}

// 6. Jump detection (0.55 s airtime + 2.1 g landing)
do {
    let engine = SkiAnalyticsEngine()
    let t0 = Date(timeIntervalSince1970: 1_700_002_000)
    let dt = 0.04
    engine.startSession(startTime: t0, title: "Jump Test", wasTwoAxisCalibrated: true)

    var t: TimeInterval = 0
    // Pre-jump downhill motion + dynamic acceleration
    for s in 0..<150 {
        let now = t0.addingTimeInterval(t)
        let snap = makeSnapshot(rot: mountRot, edgeDeg: 0, pitchDeg: 0, yawRateDegPerSec: 0, totalG: 1.32, timestamp: t)
        engine.processMotion(snap, calibration: testCal, now: now)
        if s % 25 == 0 {
            engine.processLocation(altitudeMeters: 2000.0 - t * 3.0, speedMps: 14.0, distanceDeltaMeters: 14.0, accuracyMeters: 5.0, now: now)
        }
        t += dt
    }
    // 0.56 s freefall (14 samples at 0.04 s)
    for _ in 0..<14 {
        let snap = makeSnapshot(rot: mountRot, edgeDeg: 0, pitchDeg: 0, yawRateDegPerSec: 0, totalG: 0.0, timestamp: t)
        engine.processMotion(snap, calibration: testCal, now: t0.addingTimeInterval(t))
        t += dt
    }
    // 0.16 s landing spike (2.1 g)
    for _ in 0..<4 {
        let snap = makeSnapshot(rot: mountRot, edgeDeg: 0, pitchDeg: 0, yawRateDegPerSec: 0, totalG: 2.1, timestamp: t)
        engine.processMotion(snap, calibration: testCal, now: t0.addingTimeInterval(t))
        t += dt
    }
    // 1.0 s settle
    for _ in 0..<25 {
        let snap = makeSnapshot(rot: mountRot, edgeDeg: 0, pitchDeg: 0, yawRateDegPerSec: 0, totalG: 1.0, timestamp: t)
        engine.processMotion(snap, calibration: testCal, now: t0.addingTimeInterval(t))
        t += dt
    }

    let session = engine.finalizeSession(now: t0.addingTimeInterval(t))
    expect(session.totalJumps == 1, "Jump test detects 1 jump (got \(session.totalJumps))")
    let jump = session.allJumps.first!
    expect(jump.airtimeSeconds >= 0.48 && jump.airtimeSeconds <= 0.64, "Airtime ~0.56s (got \(jump.airtimeSeconds))")
    expect(jump.landingGForce >= 1.9, "Landing G >= 1.9 (got \(jump.landingGForce))")
    print("✓ Test 6 passed: Jump detection (airtime=\(String(format: "%.2f", jump.airtimeSeconds))s, landing=\(String(format: "%.2f", jump.landingGForce))g)")
}

// 7. Multi-run automatic segmentation (Run 1 -> Lift -> Run 2 -> Pause) + Codable + CSV
do {
    let engine = SkiAnalyticsEngine()
    let t0 = Date(timeIntervalSince1970: 1_700_003_000)
    let dt = 0.04
    var t: TimeInterval = 0
    engine.startSession(startTime: t0, title: "Multi-Run Test", wasTwoAxisCalibrated: true)

    // Brief 6s warm-up downhill GPS so Run 1 is definitely active
    for s in 0..<150 {
        let now = t0.addingTimeInterval(t)
        engine.processMotion(makeSnapshot(rot: mountRot, edgeDeg: 0, pitchDeg: 5, yawRateDegPerSec: 0, totalG: 1.0, timestamp: t), calibration: testCal, now: now)
        if s % 25 == 0 {
            engine.processLocation(altitudeMeters: 2000.0 - t * 3.0, speedMps: 12.0, distanceDeltaMeters: 12.0, accuracyMeters: 5.0, now: now)
        }
        t += dt
    }

    // Run 1: 4 alternating turns while descending
    let r1StartAlt = 2000.0 - t * 3.0
    let r1BaseT = t
    feedTurns(engine: engine, cal: testCal, startTime: t0, tOffset: &t, count: 4) { currentT in
        let elapsed = currentT - r1BaseT
        return (r1StartAlt - elapsed * 3.8, 12.0, 12.0)
    }

    // Lift: 90 s ascending smoothly (no turns)
    let liftStartAlt = r1StartAlt - (t - r1BaseT) * 3.8
    let liftBaseT = t
    var lastLiftGPS = -1
    while (t - liftBaseT) < 90.0 {
        let now = t0.addingTimeInterval(t)
        let elapsed = t - liftBaseT
        engine.processMotion(makeSnapshot(rot: mountRot, edgeDeg: 0, pitchDeg: 0, yawRateDegPerSec: 0, totalG: 1.0, timestamp: t), calibration: testCal, now: now)
        if Int(elapsed) > lastLiftGPS {
            lastLiftGPS = Int(elapsed)
            engine.processLocation(altitudeMeters: liftStartAlt + elapsed * 2.5, speedMps: 4.0, distanceDeltaMeters: 4.0, accuracyMeters: 5.0, now: now)
        }
        t += dt
    }

    // Run 2: 6s descent to enter .skiing cleanly, then 6 alternating turns
    let r2StartAlt = liftStartAlt + 90.0 * 2.5
    let r2WarmBase = t
    for s in 0..<175 {
        let now = t0.addingTimeInterval(t)
        engine.processMotion(makeSnapshot(rot: mountRot, edgeDeg: 0, pitchDeg: 5, yawRateDegPerSec: 0, totalG: 1.0, timestamp: t), calibration: testCal, now: now)
        if s % 25 == 0 {
            engine.processLocation(altitudeMeters: r2StartAlt - (t - r2WarmBase) * 3.5, speedMps: 13.0, distanceDeltaMeters: 13.0, accuracyMeters: 5.0, now: now)
        }
        t += dt
    }
    let r2TurnAlt = r2StartAlt - (t - r2WarmBase) * 3.5
    let r2TurnBase = t
    feedTurns(engine: engine, cal: testCal, startTime: t0, tOffset: &t, count: 6) { currentT in
        let elapsed = currentT - r2TurnBase
        return (r2TurnAlt - elapsed * 4.0, 13.0, 13.0)
    }

    // Pause at bottom: 35 s stopped
    let pauseBase = t
    let pauseAlt = r2TurnAlt - (t - r2TurnBase) * 4.0
    var lastPauseGPS = -1
    while (t - pauseBase) < 35.0 {
        let now = t0.addingTimeInterval(t)
        engine.processMotion(makeSnapshot(rot: mountRot, edgeDeg: 0, pitchDeg: 0, yawRateDegPerSec: 0, totalG: 1.0, timestamp: t), calibration: testCal, now: now)
        if Int(t - pauseBase) > lastPauseGPS {
            lastPauseGPS = Int(t - pauseBase)
            engine.processLocation(altitudeMeters: pauseAlt, speedMps: 0.0, distanceDeltaMeters: 0.0, accuracyMeters: 5.0, now: now)
        }
        t += dt
    }

    let session = engine.finalizeSession(now: t0.addingTimeInterval(t))
    expect(session.runs.count == 2, "Multi-run test yields 2 runs (got \(session.runs.count))")
    expect(session.runs[0].turnCount == 4, "Run 1 has 4 turns (got \(session.runs[0].turnCount))")
    expect(session.runs[1].turnCount == 6, "Run 2 has 6 turns (got \(session.runs[1].turnCount))")
    expect(session.runs[0].verticalDropMeters >= 50.0, "Run 1 vertical drop >= 50m (got \(session.runs[0].verticalDropMeters))")
    expect(session.runs[1].verticalDropMeters >= 60.0, "Run 2 vertical drop >= 60m (got \(session.runs[1].verticalDropMeters))")
    print("✓ Test 7 passed: Multi-run segmentation (R1: \(session.runs[0].turnCount) turns / \(Int(session.runs[0].verticalDropMeters)) hm, R2: \(session.runs[1].turnCount) turns / \(Int(session.runs[1].verticalDropMeters)) hm)")

    // 8. Codable round-trip & CSV export
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .secondsSince1970
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .secondsSince1970
    let data = try! encoder.encode(session)
    let decoded = try! decoder.decode(SkiSession.self, from: data)
    expect(decoded.id == session.id, "Decoded session id matches")
    expect(decoded.title == session.title, "Decoded session title matches")
    expect(decoded.runCount == session.runCount, "Decoded run count matches")
    expect(decoded.totalTurns == session.totalTurns, "Decoded total turns matches")
    expect(decoded.runs[0].turnCount == session.runs[0].turnCount, "Decoded run 1 turn count matches")
    expect(decoded.runs[1].turnCount == session.runs[1].turnCount, "Decoded run 2 turn count matches")
    expectClose(decoded.runs[0].verticalDropMeters, session.runs[0].verticalDropMeters, tolerance: 1e-6, "Decoded run 1 vertical drop matches")
    expectClose(decoded.startTime.timeIntervalSince(session.startTime), 0.0, tolerance: 0.001, "Decoded startTime matches within 1ms")

    let csv = session.exportCSV()
    expect(csv.contains("## Abfahrten"), "CSV contains runs header")
    expect(csv.contains("## Kurven"), "CSV contains turns header")
    expect(csv.contains(",Links,"), "CSV contains Links turns")
    expect(csv.contains(",Rechts,"), "CSV contains Rechts turns")
    print("✓ Test 8 passed: Codable round-trip & CSV export (\(csv.count) bytes)")
}

print("\nALL \(passedChecks) SKIAIR SELF-TESTS PASSED ✅")
    }
}
