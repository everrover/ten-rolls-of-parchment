import CoreLocation

/// One-shot location for geo-tagging an entry: coordinates plus a place name from Apple's reverse geocoder
/// (the only network request it makes). Asks for "while using" permission the first time.
@MainActor
final class Location: NSObject, CLLocationManagerDelegate {
    static let shared = Location()
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<CLLocation, Error>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var denied: Bool { [.denied, .restricted].contains(manager.authorizationStatus) }

    func current() async throws -> CLLocation {
        if denied { throw AppError(403, "Location access is off for ERs Log. Turn it on in Settings › Privacy & Security › Location Services.") }
        return try await withCheckedThrowingContinuation { continuation in
            waiting.append(continuation)
            if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() } else { manager.requestLocation() }
        }
    }

    /// Coordinates (rounded to about a metre) and a short place name ("Lisbon", or the neighbourhood), when available.
    func tag() async throws -> (latitude: Double, longitude: Double, place: String?) {
        let location = try await current()
        let round = { (value: Double) in (value * 100_000).rounded() / 100_000 }
        let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first
        return (round(location.coordinate.latitude), round(location.coordinate.longitude), mark?.locality ?? mark?.subLocality ?? mark?.name)
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        let pending = waiting
        waiting = []
        for continuation in pending { continuation.resume(with: result) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard !self.waiting.isEmpty else { return }
            switch manager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
            case .denied, .restricted: self.finish(.failure(AppError(403, "Location access was not allowed.")))
            default: break
            }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in if let last = locations.last { self.finish(.success(last)) } }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(.failure(AppError(502, "Could not get your location."))) }
    }
}
