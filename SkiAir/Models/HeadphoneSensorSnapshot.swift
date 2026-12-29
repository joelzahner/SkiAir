import Foundation

struct Vector3: Sendable, Equatable, Codable {
    let x: Double
    let y: Double
    let z: Double

    var magnitude: Double {
        sqrt(x * x + y * y + z * z)
    }

    var normalized: Vector3 {
        let mag = magnitude
        guard mag > 1e-9 else { return .zero }
        return Vector3(x: x / mag, y: y / mag, z: z / mag)
    }

    var negated: Vector3 {
        Vector3(x: -x, y: -y, z: -z)
    }

    func dot(_ other: Vector3) -> Double {
        x * other.x + y * other.y + z * other.z
    }

    func cross(_ other: Vector3) -> Vector3 {
        Vector3(
            x: y * other.z - z * other.y,
            y: z * other.x - x * other.z,
            z: x * other.y - y * other.x
        )
    }

    func adding(_ other: Vector3) -> Vector3 {
        Vector3(x: x + other.x, y: y + other.y, z: z + other.z)
    }

    func subtracting(_ other: Vector3) -> Vector3 {
        Vector3(x: x - other.x, y: y - other.y, z: z - other.z)
    }

    func scaled(by factor: Double) -> Vector3 {
        Vector3(x: x * factor, y: y * factor, z: z * factor)
    }

    static let zero = Vector3(x: 0, y: 0, z: 0)
}

struct EulerAngles: Sendable, Equatable {
    /// Rotation around the lateral axis in radians.
    let pitch: Double
    /// Rotation around the longitudinal axis in radians.
    let roll: Double
    /// Rotation around the vertical axis in radians.
    let yaw: Double

    var pitchDegrees: Double { pitch * 180.0 / .pi }
    var rollDegrees: Double { roll * 180.0 / .pi }
    var yawDegrees: Double { yaw * 180.0 / .pi }

    static let zero = EulerAngles(pitch: 0, roll: 0, yaw: 0)
}

struct QuaternionData: Sendable, Equatable {
    let x: Double
    let y: Double
    let z: Double
    let w: Double

    static let identity = QuaternionData(x: 0, y: 0, z: 0, w: 1)
}

enum ActiveEarbud: Sendable, Equatable {
    case left
    case right
    case defaultLocation

    var label: String {
        switch self {
        case .left:
            return "Links"
        case .right:
            return "Rechts"
        case .defaultLocation:
            return "Standard"
        }
    }

    var badge: String {
        switch self {
        case .left:
            return "L"
        case .right:
            return "R"
        case .defaultLocation:
            return "—"
        }
    }
}

enum HeadphoneActivityState: Sendable, Equatable {
    case unavailable
    case unknown
    case stationary
    case walking
    case running
    case moving

    var label: String {
        switch self {
        case .unavailable:
            return "Nicht verfügbar"
        case .unknown:
            return "Unbekannt"
        case .stationary:
            return "Ruhig"
        case .walking:
            return "Gehen"
        case .running:
            return "Laufen"
        case .moving:
            return "Bewegung"
        }
    }

    var symbolName: String {
        switch self {
        case .unavailable:
            return "minus.circle"
        case .unknown:
            return "questionmark.circle"
        case .stationary:
            return "figure.stand"
        case .walking:
            return "figure.walk"
        case .running:
            return "figure.run"
        case .moving:
            return "waveform.path.ecg"
        }
    }
}

enum ConnectionState: Sendable, Equatable {
    case unsupported
    case permissionDenied
    case paused
    case waitingForHeadphones
    case connected

    var label: String {
        switch self {
        case .unsupported:
            return "Nicht unterstützt"
        case .permissionDenied:
            return "Zugriff verweigert"
        case .paused:
            return "Pausiert"
        case .waitingForHeadphones:
            return "Warte auf AirPods"
        case .connected:
            return "Verbunden"
        }
    }

    var detail: String {
        switch self {
        case .unsupported:
            return "Dieses Gerät unterstützt keine Kopfhörer-Bewegungssensoren (CoreMotion)."
        case .permissionDenied:
            return "Bitte erlaube den Zugriff auf «Bewegung & Fitness» in den iPhone-Einstellungen, damit die Sensordaten der AirPods Pro 2 ausgelesen werden können."
        case .paused:
            return "Die Sensormessung ist pausiert."
        case .waitingForHeadphones:
            return "Verbinde deine AirPods Pro 2 per Bluetooth und setze mindestens einen Ohrhörer ins Ohr. Die Daten starten automatisch."
        case .connected:
            return "Live-Sensordaten werden empfangen."
        }
    }
}

enum RotationUnit: String, CaseIterable, Identifiable, Sendable {
    case degreesPerSecond
    case radiansPerSecond

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .degreesPerSecond:
            return "°/s"
        case .radiansPerSecond:
            return "rad/s"
        }
    }

    var menuTitle: String {
        switch self {
        case .degreesPerSecond:
            return "Grad pro Sekunde (°/s)"
        case .radiansPerSecond:
            return "Radiant pro Sekunde (rad/s)"
        }
    }

    func convert(radiansPerSecond value: Double) -> Double {
        switch self {
        case .degreesPerSecond:
            return value * 180.0 / .pi
        case .radiansPerSecond:
            return value
        }
    }

    var barReferenceRange: Double {
        switch self {
        case .degreesPerSecond:
            return 180.0
        case .radiansPerSecond:
            return .pi
        }
    }
}

struct HeadphoneSensorSnapshot: Sendable, Equatable {
    let attitude: EulerAngles
    let quaternion: QuaternionData
    /// Angular velocity in radians per second.
    let rotationRate: Vector3
    /// Linear acceleration without gravity in g (1 g ≈ 9.80665 m/s²).
    let userAcceleration: Vector3
    /// Gravity vector in g.
    let gravity: Vector3
    let sensorLocation: ActiveEarbud
    /// TimeInterval since boot from CMDeviceMotion.timestamp.
    let timestamp: TimeInterval

    static let empty = HeadphoneSensorSnapshot(
        attitude: .zero,
        quaternion: .identity,
        rotationRate: .zero,
        userAcceleration: .zero,
        gravity: .zero,
        sensorLocation: .defaultLocation,
        timestamp: 0
    )
}
