import CoreLocation
import Foundation

/// Optional location + compass reader for `SolarMath`. Location is requested only
/// after the user opts in; readings stay on-device and are never sent anywhere.
final class SolarLocationProvider: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
    private let manager = CLLocationManager()
    private var coordinate: CLLocationCoordinate2D?
    private var headingDegrees: Double?
    private var hasStarted = false

    /// Called with the newest solar observation, or nil when location is unavailable.
    var onUpdate: (@Sendable (SolarObservation?) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 25
        manager.headingFilter = 5
    }

    var authorizationStatus: CLAuthorizationStatus {
        manager.authorizationStatus
    }

    /// Asks for location access when undecided; otherwise starts updates if allowed.
    func requestAccessAndStart() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            start()
        case .denied, .restricted:
            onUpdate?(nil)
        @unknown default:
            onUpdate?(nil)
        }
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
    }

    func stop() {
        hasStarted = false
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    private func emit() {
        guard let coordinate else {
            onUpdate?(nil)
            return
        }
        let now = Date()
        let offsetHours = Double(TimeZone.current.secondsFromGMT(for: now)) / 3600.0
        let observation = SolarObservation(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            headingDegrees: headingDegrees,
            date: now,
            utcOffsetHours: offsetHours
        )
        onUpdate?(observation)
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            start()
        case .denied, .restricted:
            onUpdate?(nil)
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        coordinate = location.coordinate
        emit()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        if newHeading.trueHeading >= 0 {
            headingDegrees = Double(newHeading.trueHeading)
        } else if newHeading.magneticHeading >= 0 {
            headingDegrees = Double(newHeading.magneticHeading)
        }
        emit()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // Keep the last observation; the SunAdvisor falls back to frame analysis.
    }
}
