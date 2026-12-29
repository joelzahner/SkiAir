import CoreLocation
import CoreMotion
import Foundation

private final class LocationBridge: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
    private let manager = CLLocationManager()
    private var lastLocation: CLLocation?

    var onAuthorizationChanged: (@Sendable (CLAuthorizationStatus) -> Void)?
    var onLocationSample: (@Sendable (_ altitude: Double, _ speedMps: Double, _ distanceDelta: Double, _ accuracy: Double) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .otherNavigation
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 3
        manager.pausesLocationUpdatesAutomatically = false
    }

    var authorizationStatus: CLAuthorizationStatus {
        manager.authorizationStatus
    }

    func requestPermission() {
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if status == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
        }
    }

    func startUpdates(enableBackground: Bool) {
        let status = manager.authorizationStatus
        guard status == .authorizedWhenInUse || status == .authorizedAlways else { return }

        if enableBackground && status == .authorizedAlways {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
        } else {
            manager.allowsBackgroundLocationUpdates = enableBackground && status == .authorizedWhenInUse
            manager.showsBackgroundLocationIndicator = enableBackground
        }
        lastLocation = nil
        manager.startUpdatingLocation()
    }

    func stopUpdates() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        manager.showsBackgroundLocationIndicator = false
        lastLocation = nil
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onAuthorizationChanged?(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for location in locations {
            guard location.horizontalAccuracy >= 0 && location.horizontalAccuracy <= 100 else { continue }
            let delta: Double
            if let prev = lastLocation {
                delta = location.distance(from: prev)
            } else {
                delta = 0
            }
            lastLocation = location
            onLocationSample?(
                location.altitude,
                location.speed,
                delta,
                location.horizontalAccuracy
            )
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Ignore transient location errors while waiting for GPS lock outdoors.
    }
}

@MainActor
final class LocationAltitudeService: ObservableObject {
    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published private(set) var currentSpeedKmh: Double?
    @Published private(set) var currentAltitudeMeters: Double?
    @Published private(set) var isGPSActive: Bool = false
    @Published private(set) var barometerAvailable: Bool = CMAltimeter.isRelativeAltitudeAvailable()

    var onLocationUpdate: ((_ altitude: Double, _ speedMps: Double, _ distanceDelta: Double, _ accuracy: Double) -> Void)?
    var onBarometerUpdate: ((_ relativeAltitudeMeters: Double) -> Void)?

    private let bridge = LocationBridge()
    private let altimeter = CMAltimeter()
    private let altimeterQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "ch.joelzahner.skiair.altimeter"
        queue.maxConcurrentOperationCount = 1
        return queue
    }()
    private var isTracking: Bool = false
    private var isBarometerActive: Bool = false

    init() {
        authorizationStatus = bridge.authorizationStatus
        bridge.onAuthorizationChanged = { [weak self] status in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.authorizationStatus = status
                if self.isTracking {
                    if status == .authorizedWhenInUse || status == .authorizedAlways {
                        self.bridge.startUpdates(enableBackground: true)
                    } else if status == .denied || status == .restricted {
                        self.isGPSActive = false
                    }
                }
            }
        }
        bridge.onLocationSample = { [weak self] alt, speedMps, delta, accuracy in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isGPSActive = true
                if accuracy <= 65 {
                    self.currentAltitudeMeters = alt
                }
                if speedMps >= 0 {
                    self.currentSpeedKmh = speedMps * 3.6
                }
                self.onLocationUpdate?(alt, speedMps, delta, accuracy)
            }
        }
    }

    deinit {
        bridge.stopUpdates()
        altimeter.stopRelativeAltitudeUpdates()
    }

    var hasAlwaysPermission: Bool {
        authorizationStatus == .authorizedAlways
    }

    var hasAnyLocationPermission: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    func requestAuthorization() {
        bridge.requestPermission()
    }

    func startTracking(useGPS: Bool) {
        isTracking = true
        if useGPS {
            if hasAnyLocationPermission {
                bridge.startUpdates(enableBackground: true)
            } else if authorizationStatus == .notDetermined {
                bridge.requestPermission()
            }
        }

        if CMAltimeter.isRelativeAltitudeAvailable() && !isBarometerActive {
            isBarometerActive = true
            altimeter.startRelativeAltitudeUpdates(to: altimeterQueue) { [weak self] data, error in
                guard error == nil, let data else { return }
                let relAlt = data.relativeAltitude.doubleValue
                Task { @MainActor [weak self] in
                    self?.onBarometerUpdate?(relAlt)
                }
            }
        }
    }

    func stopTracking() {
        isTracking = false
        isGPSActive = false
        currentSpeedKmh = nil
        bridge.stopUpdates()
        if isBarometerActive {
            altimeter.stopRelativeAltitudeUpdates()
            isBarometerActive = false
        }
    }
}
