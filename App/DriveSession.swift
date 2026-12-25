import Combine
import CoreLocation

/// Explicit opt-in: keep the lyrics process eligible for background execution.
/// Coordinates are neither read, stored nor transmitted.
@MainActor
final class DriveSession: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = DriveSession()
    @Published var status = "Background sync is off"
    private let manager = CLLocationManager()
    private var requested = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        manager.distanceFilter = 1000
        manager.activityType = .other
        manager.pausesLocationUpdatesAutomatically = false
    }

    func start() {
        requested = true
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        else { applyAuthorization() }
    }

    func requestAlways() { manager.requestAlwaysAuthorization() }

    func stop() {
        requested = false
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        status = "Background sync stopped"
    }

    private func applyAuthorization() {
        guard requested else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
            manager.startUpdatingLocation()
            status = manager.authorizationStatus == .authorizedAlways ? "Background sync is on" : "On; Always location access is recommended for auto-start"
        case .denied, .restricted:
            status = "Location not allowed: lyrics only work with the app open or from already scheduled widget lines"
        default:
            status = "Choose location access on your phone"
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.applyAuthorization() }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.status = "Background location unavailable, check permissions on your phone" }
    }
}
