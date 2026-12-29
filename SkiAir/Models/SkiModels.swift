import Foundation

// MARK: - Boot Mounting Calibration

struct SkiBootCalibration: Codable, Sendable, Equatable {
    /// Unit vector pointing straight UP in the mounted sensor frame (`-g_0`).
    let upAxis: Vector3
    /// Optional unit vector pointing FORWARD toward the ski tip in the mounted sensor frame.
    let forwardAxis: Vector3?
    /// Optional unit vector pointing RIGHT in the mounted sensor frame (`forward × up`).
    let rightAxis: Vector3?
    let calibratedAt: Date

    var isTwoAxis: Bool {
        forwardAxis != nil && rightAxis != nil
    }

    static func fromNeutralGravity(_ g: Vector3, at date: Date = Date()) -> SkiBootCalibration? {
        guard g.magnitude > 0.5 else { return nil }
        return SkiBootCalibration(
            upAxis: g.normalized.negated,
            forwardAxis: nil,
            rightAxis: nil,
            calibratedAt: date
        )
    }

    func withForwardLeanGravity(_ gLean: Vector3, at date: Date = Date()) -> SkiBootCalibration? {
        guard gLean.magnitude > 0.5 else { return nil }
        let gHat = gLean.normalized
        let fProj = gHat.subtracting(upAxis.scaled(by: gHat.dot(upAxis)))
        guard fProj.magnitude >= 0.15 else { return nil }

        let forward = fProj.normalized
        let right = forward.cross(upAxis).normalized
        guard right.magnitude > 0.5 else { return nil }

        return SkiBootCalibration(
            upAxis: upAxis,
            forwardAxis: forward,
            rightAxis: right,
            calibratedAt: date
        )
    }

    /// Computes ski boot edging and forward/back pitch angles from the current gravity vector.
    /// Convention: `+signedEdgeDegrees` = edging right (right turn), `-signedEdgeDegrees` = edging left (left turn).
    func computeAngles(
        gravity g: Vector3,
        worldYawRateDegPerSec: Double
    ) -> (signedEdgeDegrees: Double, absEdgeDegrees: Double, pitchDegrees: Double) {
        guard g.magnitude > 0.1 else { return (0, 0, 0) }
        let gHat = g.normalized

        if let forward = forwardAxis, let right = rightAxis {
            let downComponent = -gHat.dot(upAxis)
            let edge = atan2(gHat.dot(right), downComponent) * 180.0 / .pi
            let pitch = atan2(gHat.dot(forward), downComponent) * 180.0 / .pi
            return (edge, abs(edge), pitch)
        } else {
            let cosTheta = max(-1.0, min(1.0, -gHat.dot(upAxis)))
            let tilt = acos(cosTheta) * 180.0 / .pi
            let signed: Double
            if worldYawRateDegPerSec > 4.0 {
                signed = -tilt
            } else if worldYawRateDegPerSec < -4.0 {
                signed = tilt
            } else {
                signed = tilt
            }
            return (signed, tilt, 0.0)
        }
    }
}

// MARK: - Core Enums

enum TurnDirection: String, Codable, Sendable {
    case left
    case right

    var label: String {
        switch self {
        case .left:
            return "Links"
        case .right:
            return "Rechts"
        }
    }

    var badge: String {
        switch self {
        case .left:
            return "L"
        case .right:
            return "R"
        }
    }
}

enum SkiPhase: String, Codable, Sendable {
    case idle
    case skiing
    case lift
    case paused

    var label: String {
        switch self {
        case .idle:
            return "Bereit"
        case .skiing:
            return "Abfahrt"
        case .lift:
            return "Lift"
        case .paused:
            return "Pause"
        }
    }
}

// MARK: - Turn, Jump & Sample Records

struct SkiTurn: Identifiable, Codable, Sendable, Equatable, Hashable {
    let id: UUID
    let index: Int
    let direction: TurnDirection
    let startTime: Date
    let endTime: Date
    let duration: TimeInterval
    let peakEdgeAngleDeg: Double
    let meanEdgeAngleDeg: Double
    let peakGForce: Double
    let meanGForce: Double
    let yawChangeDeg: Double
    let peakRollRateDegPerSec: Double
    let edgeTransitionSeconds: Double?
    let chatterIndex: Double
    let carvingScore: Int
    let speedKmh: Double?
}

struct JumpEvent: Identifiable, Codable, Sendable, Equatable, Hashable {
    let id: UUID
    let timestamp: Date
    let airtimeSeconds: TimeInterval
    let landingGForce: Double
    let estimatedHeightMeters: Double

    static func estimatedHeight(airtimeSeconds: TimeInterval) -> Double {
        0.125 * 9.80665 * airtimeSeconds * airtimeSeconds
    }
}

struct TelemetrySample: Identifiable, Codable, Sendable, Equatable, Hashable {
    let id: UUID
    let elapsedSeconds: TimeInterval
    let signedEdgeAngleDeg: Double
    let peakAbsEdgeAngleDeg: Double
    let gForce: Double
    let speedKmh: Double?
    let altitudeMeters: Double?
}

// MARK: - Run Summary

struct SkiRun: Identifiable, Codable, Sendable, Equatable, Hashable {
    let id: UUID
    let runNumber: Int
    let startTime: Date
    let endTime: Date
    let duration: TimeInterval
    let turns: [SkiTurn]
    let jumps: [JumpEvent]
    let samples: [TelemetrySample]

    let verticalDropMeters: Double
    let distanceMeters: Double
    let startAltitudeMeters: Double?
    let endAltitudeMeters: Double?
    let maxSpeedKmh: Double?
    let avgSpeedKmh: Double?
    let avgSlopeDegrees: Double?

    let maxEdgeAngleDeg: Double
    let avgPeakEdgeAngleDeg: Double
    let maxEdgeLeftDeg: Double
    let maxEdgeRightDeg: Double
    let avgEdgeLeftDeg: Double
    let avgEdgeRightDeg: Double

    let maxGForce: Double
    let avgTurnGForce: Double
    let peakImpactG: Double
    let avgEdgeTransitionSeconds: Double?
    let avgChatterIndex: Double
    let carvingScore: Int

    var turnCount: Int { turns.count }

    var leftTurnCount: Int {
        turns.reduce(0) { $0 + ($1.direction == .left ? 1 : 0) }
    }

    var rightTurnCount: Int {
        turns.reduce(0) { $0 + ($1.direction == .right ? 1 : 0) }
    }

    var turnsPerMinute: Double {
        guard duration > 1 else { return 0 }
        return Double(turns.count) / (duration / 60.0)
    }

    var turnsPer100Hm: Double? {
        guard verticalDropMeters >= 20, !turns.isEmpty else { return nil }
        return Double(turns.count) / (verticalDropMeters / 100.0)
    }

    var symmetryPercent: Int? {
        guard leftTurnCount >= 1, rightTurnCount >= 1 else { return nil }
        let maxEdge = max(avgEdgeLeftDeg, avgEdgeRightDeg)
        let edgeRatio = maxEdge > 1e-3 ? min(avgEdgeLeftDeg, avgEdgeRightDeg) / maxEdge : 1.0

        let leftTurns = turns.filter { $0.direction == .left }
        let rightTurns = turns.filter { $0.direction == .right }
        let avgGLeft = leftTurns.reduce(0.0) { $0 + $1.peakGForce } / Double(leftTurns.count)
        let avgGRight = rightTurns.reduce(0.0) { $0 + $1.peakGForce } / Double(rightTurns.count)
        let maxG = max(avgGLeft, avgGRight)
        let gRatio = maxG > 1e-3 ? min(avgGLeft, avgGRight) / maxG : 1.0

        let score = (edgeRatio * 0.65 + gRatio * 0.35) * 100.0
        return max(0, min(100, Int(score.rounded())))
    }

    var symmetryNote: String {
        guard leftTurnCount >= 1, rightTurnCount >= 1 else {
            return "Zu wenige Kurven auf beiden Seiten"
        }
        let diff = avgEdgeLeftDeg - avgEdgeRightDeg
        let rounded = Int(abs(diff).rounded())
        if rounded <= 2 {
            return "Ausgeglichen"
        } else if diff > 0 {
            return "Linkskurven \(rounded)° steiler"
        } else {
            return "Rechtskurven \(rounded)° steiler"
        }
    }

    var chatterLabel: String {
        Self.chatterDescription(for: avgChatterIndex)
    }

    static func chatterDescription(for index: Double) -> String {
        if index < 0.14 {
            return "Sehr ruhig"
        } else if index < 0.28 {
            return "Ruhig"
        } else if index < 0.48 {
            return "Mittel"
        } else {
            return "Unruhig"
        }
    }

    static func build(
        id: UUID = UUID(),
        runNumber: Int,
        startTime: Date,
        endTime: Date,
        turns: [SkiTurn],
        jumps: [JumpEvent],
        samples: [TelemetrySample],
        verticalDropMeters: Double,
        distanceMeters: Double,
        startAltitudeMeters: Double?,
        endAltitudeMeters: Double?,
        maxSpeedKmh: Double?,
        avgSpeedKmh: Double?,
        peakImpactG: Double
    ) -> SkiRun {
        let duration = max(0, endTime.timeIntervalSince(startTime))
        let leftTurns = turns.filter { $0.direction == .left }
        let rightTurns = turns.filter { $0.direction == .right }

        let maxEdgeLeft = leftTurns.map(\.peakEdgeAngleDeg).max() ?? 0
        let maxEdgeRight = rightTurns.map(\.peakEdgeAngleDeg).max() ?? 0
        let avgEdgeLeft = leftTurns.isEmpty ? 0 : leftTurns.reduce(0.0) { $0 + $1.peakEdgeAngleDeg } / Double(leftTurns.count)
        let avgEdgeRight = rightTurns.isEmpty ? 0 : rightTurns.reduce(0.0) { $0 + $1.peakEdgeAngleDeg } / Double(rightTurns.count)

        let maxEdgeFromSamples = samples.map(\.peakAbsEdgeAngleDeg).max() ?? 0
        let maxEdge = max(max(maxEdgeLeft, maxEdgeRight), maxEdgeFromSamples)
        let avgPeakEdge = turns.isEmpty ? 0 : turns.reduce(0.0) { $0 + $1.peakEdgeAngleDeg } / Double(turns.count)

        let maxGFromSamples = samples.map(\.gForce).max() ?? 0
        let maxGFromTurns = turns.map(\.peakGForce).max() ?? 0
        let maxG = max(maxGFromTurns, maxGFromSamples)
        let avgTurnG = turns.isEmpty ? 0 : turns.reduce(0.0) { $0 + $1.peakGForce } / Double(turns.count)

        let transitions = turns.compactMap(\.edgeTransitionSeconds)
        let avgTransition = transitions.isEmpty ? nil : transitions.reduce(0.0, +) / Double(transitions.count)

        let avgChatter = turns.isEmpty ? 0 : turns.reduce(0.0) { $0 + $1.chatterIndex } / Double(turns.count)
        let carvingScore = turns.isEmpty ? 0 : Int((Double(turns.reduce(0) { $0 + $1.carvingScore }) / Double(turns.count)).rounded())

        let avgSlope: Double?
        if verticalDropMeters >= 15, distanceMeters > verticalDropMeters {
            let sinSlope = min(1.0, max(0.0, verticalDropMeters / distanceMeters))
            avgSlope = asin(sinSlope) * 180.0 / .pi
        } else {
            avgSlope = nil
        }

        let indexedTurns = turns.enumerated().map { offset, turn in
            SkiTurn(
                id: turn.id,
                index: offset + 1,
                direction: turn.direction,
                startTime: turn.startTime,
                endTime: turn.endTime,
                duration: turn.duration,
                peakEdgeAngleDeg: turn.peakEdgeAngleDeg,
                meanEdgeAngleDeg: turn.meanEdgeAngleDeg,
                peakGForce: turn.peakGForce,
                meanGForce: turn.meanGForce,
                yawChangeDeg: turn.yawChangeDeg,
                peakRollRateDegPerSec: turn.peakRollRateDegPerSec,
                edgeTransitionSeconds: turn.edgeTransitionSeconds,
                chatterIndex: turn.chatterIndex,
                carvingScore: turn.carvingScore,
                speedKmh: turn.speedKmh
            )
        }

        return SkiRun(
            id: id,
            runNumber: runNumber,
            startTime: startTime,
            endTime: endTime,
            duration: duration,
            turns: indexedTurns,
            jumps: jumps,
            samples: samples,
            verticalDropMeters: max(0, verticalDropMeters),
            distanceMeters: max(0, distanceMeters),
            startAltitudeMeters: startAltitudeMeters,
            endAltitudeMeters: endAltitudeMeters,
            maxSpeedKmh: maxSpeedKmh,
            avgSpeedKmh: avgSpeedKmh,
            avgSlopeDegrees: avgSlope,
            maxEdgeAngleDeg: maxEdge,
            avgPeakEdgeAngleDeg: avgPeakEdge,
            maxEdgeLeftDeg: maxEdgeLeft,
            maxEdgeRightDeg: maxEdgeRight,
            avgEdgeLeftDeg: avgEdgeLeft,
            avgEdgeRightDeg: avgEdgeRight,
            maxGForce: maxG,
            avgTurnGForce: avgTurnG,
            peakImpactG: max(peakImpactG, maxG),
            avgEdgeTransitionSeconds: avgTransition,
            avgChatterIndex: avgChatter,
            carvingScore: carvingScore
        )
    }
}

// MARK: - Ski Session (Skitag)

struct SkiSession: Identifiable, Codable, Sendable, Equatable, Hashable {
    let id: UUID
    let title: String
    let startTime: Date
    let endTime: Date
    let runs: [SkiRun]
    let totalSkiingDuration: TimeInterval
    let totalLiftDuration: TimeInterval
    let totalPausedDuration: TimeInterval
    let usedGPS: Bool
    let wasTwoAxisCalibrated: Bool

    var totalDuration: TimeInterval {
        max(0, endTime.timeIntervalSince(startTime))
    }

    var runCount: Int { runs.count }

    var totalTurns: Int {
        runs.reduce(0) { $0 + $1.turnCount }
    }

    var leftTurnCount: Int {
        runs.reduce(0) { $0 + $1.leftTurnCount }
    }

    var rightTurnCount: Int {
        runs.reduce(0) { $0 + $1.rightTurnCount }
    }

    var allTurns: [SkiTurn] {
        runs.flatMap(\.turns)
    }

    var allJumps: [JumpEvent] {
        runs.flatMap(\.jumps)
    }

    var totalJumps: Int {
        runs.reduce(0) { $0 + $1.jumps.count }
    }

    var longestAirtimeSeconds: TimeInterval {
        allJumps.map(\.airtimeSeconds).max() ?? 0
    }

    var totalVerticalDropMeters: Double {
        runs.reduce(0.0) { $0 + $1.verticalDropMeters }
    }

    var totalDistanceMeters: Double {
        runs.reduce(0.0) { $0 + $1.distanceMeters }
    }

    var maxEdgeAngleDeg: Double {
        runs.map(\.maxEdgeAngleDeg).max() ?? 0
    }

    var maxEdgeLeftDeg: Double {
        runs.map(\.maxEdgeLeftDeg).max() ?? 0
    }

    var maxEdgeRightDeg: Double {
        runs.map(\.maxEdgeRightDeg).max() ?? 0
    }

    var avgEdgeLeftDeg: Double {
        let left = allTurns.filter { $0.direction == .left }
        guard !left.isEmpty else { return 0 }
        return left.reduce(0.0) { $0 + $1.peakEdgeAngleDeg } / Double(left.count)
    }

    var avgEdgeRightDeg: Double {
        let right = allTurns.filter { $0.direction == .right }
        guard !right.isEmpty else { return 0 }
        return right.reduce(0.0) { $0 + $1.peakEdgeAngleDeg } / Double(right.count)
    }

    var avgGLeft: Double {
        let left = allTurns.filter { $0.direction == .left }
        guard !left.isEmpty else { return 0 }
        return left.reduce(0.0) { $0 + $1.peakGForce } / Double(left.count)
    }

    var avgGRight: Double {
        let right = allTurns.filter { $0.direction == .right }
        guard !right.isEmpty else { return 0 }
        return right.reduce(0.0) { $0 + $1.peakGForce } / Double(right.count)
    }

    var avgPeakEdgeAngleDeg: Double {
        let turns = allTurns
        guard !turns.isEmpty else { return 0 }
        return turns.reduce(0.0) { $0 + $1.peakEdgeAngleDeg } / Double(turns.count)
    }

    var maxGForce: Double {
        runs.map(\.maxGForce).max() ?? 0
    }

    var avgTurnGForce: Double {
        let turns = allTurns
        guard !turns.isEmpty else { return 0 }
        return turns.reduce(0.0) { $0 + $1.peakGForce } / Double(turns.count)
    }

    var peakImpactG: Double {
        runs.map(\.peakImpactG).max() ?? 0
    }

    var maxSpeedKmh: Double? {
        runs.compactMap(\.maxSpeedKmh).max()
    }

    var avgEdgeTransitionSeconds: Double? {
        let transitions = allTurns.compactMap(\.edgeTransitionSeconds)
        guard !transitions.isEmpty else { return nil }
        return transitions.reduce(0.0, +) / Double(transitions.count)
    }

    var avgChatterIndex: Double {
        let turns = allTurns
        guard !turns.isEmpty else { return 0 }
        return turns.reduce(0.0) { $0 + $1.chatterIndex } / Double(turns.count)
    }

    var chatterLabel: String {
        SkiRun.chatterDescription(for: avgChatterIndex)
    }

    var avgCarvingScore: Int {
        let turns = allTurns
        guard !turns.isEmpty else { return 0 }
        return Int((Double(turns.reduce(0) { $0 + $1.carvingScore }) / Double(turns.count)).rounded())
    }

    var turnsPerMinute: Double {
        guard totalSkiingDuration > 1 else { return 0 }
        return Double(totalTurns) / (totalSkiingDuration / 60.0)
    }

    var symmetryPercent: Int? {
        guard leftTurnCount >= 1, rightTurnCount >= 1 else { return nil }
        let maxEdge = max(avgEdgeLeftDeg, avgEdgeRightDeg)
        let edgeRatio = maxEdge > 1e-3 ? min(avgEdgeLeftDeg, avgEdgeRightDeg) / maxEdge : 1.0
        let maxG = max(avgGLeft, avgGRight)
        let gRatio = maxG > 1e-3 ? min(avgGLeft, avgGRight) / maxG : 1.0
        let score = (edgeRatio * 0.65 + gRatio * 0.35) * 100.0
        return max(0, min(100, Int(score.rounded())))
    }

    var symmetryNote: String {
        guard leftTurnCount >= 1, rightTurnCount >= 1 else {
            return "Zu wenige Kurven auf beiden Seiten"
        }
        let diff = avgEdgeLeftDeg - avgEdgeRightDeg
        let rounded = Int(abs(diff).rounded())
        if rounded <= 2 {
            return "Ausgeglichen"
        } else if diff > 0 {
            return "Linkskurven \(rounded)° steiler"
        } else {
            return "Rechtskurven \(rounded)° steiler"
        }
    }

    func exportCSV() -> String {
        let iso = ISO8601DateFormatter()
        var lines: [String] = []

        lines.append("# SkiAir Export")
        lines.append("# Skitag,\(csvEscape(title))")
        lines.append("# Start,\(iso.string(from: startTime))")
        lines.append("# Ende,\(iso.string(from: endTime))")
        lines.append("# Abfahrten,\(runCount)")
        lines.append("# Kurven Gesamt,\(totalTurns)")
        lines.append("# Linkskurven,\(leftTurnCount)")
        lines.append("# Rechtskurven,\(rightTurnCount)")
        lines.append("# Hoehenmeter (m),\(fmt(totalVerticalDropMeters, 1))")
        lines.append("# Distanz (m),\(fmt(totalDistanceMeters, 1))")
        lines.append("# Max Schraeglage (deg),\(fmt(maxEdgeAngleDeg, 1))")
        lines.append("# Max G-Kraft (g),\(fmt(maxGForce, 2))")
        lines.append("# Carving-Score,\(avgCarvingScore)")
        lines.append("")

        lines.append("## Abfahrten")
        lines.append("Abfahrt,Start,Ende,Dauer_s,Kurven,Links,Rechts,Hoehenmeter_m,Distanz_m,Max_Tempo_kmh,Avg_Tempo_kmh,Max_Schraeglage_deg,Avg_Schraeglage_deg,Max_G,Avg_Kurven_G,Peak_Impact_G,Umkanten_s,Laufruhe_Index,Carving_Score,Spruenge")
        for run in runs {
            let row = [
                "\(run.runNumber)",
                iso.string(from: run.startTime),
                iso.string(from: run.endTime),
                fmt(run.duration, 1),
                "\(run.turnCount)",
                "\(run.leftTurnCount)",
                "\(run.rightTurnCount)",
                fmt(run.verticalDropMeters, 1),
                fmt(run.distanceMeters, 1),
                run.maxSpeedKmh.map { fmt($0, 1) } ?? "",
                run.avgSpeedKmh.map { fmt($0, 1) } ?? "",
                fmt(run.maxEdgeAngleDeg, 1),
                fmt(run.avgPeakEdgeAngleDeg, 1),
                fmt(run.maxGForce, 2),
                fmt(run.avgTurnGForce, 2),
                fmt(run.peakImpactG, 2),
                run.avgEdgeTransitionSeconds.map { fmt($0, 2) } ?? "",
                fmt(run.avgChatterIndex, 3),
                "\(run.carvingScore)",
                "\(run.jumps.count)"
            ]
            lines.append(row.joined(separator: ","))
        }

        lines.append("")
        lines.append("## Kurven")
        lines.append("Abfahrt,Kurve,Richtung,Start,Dauer_s,Peak_Schraeglage_deg,Mean_Schraeglage_deg,Peak_G,Mean_G,Drehwinkel_deg,Peak_Rollrate_deg_s,Umkanten_s,Laufruhe_Index,Carving_Score,Tempo_kmh")
        for run in runs {
            for turn in run.turns {
                let row = [
                    "\(run.runNumber)",
                    "\(turn.index)",
                    turn.direction.label,
                    iso.string(from: turn.startTime),
                    fmt(turn.duration, 2),
                    fmt(turn.peakEdgeAngleDeg, 1),
                    fmt(turn.meanEdgeAngleDeg, 1),
                    fmt(turn.peakGForce, 2),
                    fmt(turn.meanGForce, 2),
                    fmt(turn.yawChangeDeg, 1),
                    fmt(turn.peakRollRateDegPerSec, 1),
                    turn.edgeTransitionSeconds.map { fmt($0, 2) } ?? "",
                    fmt(turn.chatterIndex, 3),
                    "\(turn.carvingScore)",
                    turn.speedKmh.map { fmt($0, 1) } ?? ""
                ]
                lines.append(row.joined(separator: ","))
            }
        }

        return lines.joined(separator: "\n") + "\n"
    }

    private func fmt(_ value: Double, _ decimals: Int) -> String {
        String(format: "%.\(decimals)f", value)
    }

    private func csvEscape(_ text: String) -> String {
        if text.contains(",") || text.contains("\"") || text.contains("\n") {
            return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return text
    }
}

// MARK: - Live Telemetry Snapshot

struct LiveSkiTelemetry: Sendable, Equatable {
    var phase: SkiPhase
    var signedEdgeAngleDeg: Double
    var absEdgeAngleDeg: Double
    var pitchDeg: Double
    var smoothGForce: Double
    var rawGForce: Double
    var worldYawRateDegPerSec: Double
    var chatterIndex: Double

    var currentSpeedKmh: Double?
    var currentAltitudeMeters: Double?
    var gpsActive: Bool

    var sessionElapsed: TimeInterval
    var currentRunNumber: Int
    var currentRunTurns: Int
    var currentRunLeftTurns: Int
    var currentRunRightTurns: Int
    var currentRunMaxEdgeDeg: Double
    var currentRunMaxG: Double
    var currentRunVerticalDrop: Double

    var totalRuns: Int
    var totalTurns: Int
    var totalLeftTurns: Int
    var totalRightTurns: Int
    var sessionMaxEdgeDeg: Double
    var sessionMaxG: Double
    var sessionVerticalDrop: Double
    var sessionMaxSpeedKmh: Double?
    var totalJumps: Int
    var lastTurn: SkiTurn?

    static let empty = LiveSkiTelemetry(
        phase: .idle,
        signedEdgeAngleDeg: 0,
        absEdgeAngleDeg: 0,
        pitchDeg: 0,
        smoothGForce: 1.0,
        rawGForce: 1.0,
        worldYawRateDegPerSec: 0,
        chatterIndex: 0,
        currentSpeedKmh: nil,
        currentAltitudeMeters: nil,
        gpsActive: false,
        sessionElapsed: 0,
        currentRunNumber: 0,
        currentRunTurns: 0,
        currentRunLeftTurns: 0,
        currentRunRightTurns: 0,
        currentRunMaxEdgeDeg: 0,
        currentRunMaxG: 0,
        currentRunVerticalDrop: 0,
        totalRuns: 0,
        totalTurns: 0,
        totalLeftTurns: 0,
        totalRightTurns: 0,
        sessionMaxEdgeDeg: 0,
        sessionMaxG: 0,
        sessionVerticalDrop: 0,
        sessionMaxSpeedKmh: nil,
        totalJumps: 0,
        lastTurn: nil
    )
}
