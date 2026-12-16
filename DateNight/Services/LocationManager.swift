import Foundation
import CoreLocation
import Observation
import DateNightCore

@MainActor
@Observable
final class LocationManager: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var currentLocation: CLLocationCoordinate2D?
    var authorizationStatus: CLAuthorizationStatus = .notDetermined
    /// Last error reported by Core Location; cleared when a fix arrives.
    var lastError: Error?

    var isDeniedOrRestricted: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    /// Where route/drive-time calculations start: the real location, or the Dallas default.
    var effectiveOrigin: CLLocationCoordinate2D {
        currentLocation ?? MapSearchService.defaultCoordinate
    }

    /// True when `effectiveOrigin` is the Dallas fallback because location is denied or failed.
    var isUsingFallbackLocation: Bool {
        currentLocation == nil && (isDeniedOrRestricted || lastError != nil)
    }

    var fallbackMessage: String {
        isDeniedOrRestricted
            ? "Location is off, so drive times start from downtown Dallas. Enable location in Settings for accurate routes."
            : "Couldn't get your location, so drive times start from downtown Dallas."
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        authorizationStatus = manager.authorizationStatus
    }

    func requestLocation() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            manager.requestLocation()
        }
    }

    var currentGeoCoordinate: GeoCoordinate? {
        guard let loc = currentLocation else { return nil }
        return GeoCoordinate(latitude: loc.latitude, longitude: loc.longitude)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coord = locations.last?.coordinate else { return }
        Task { @MainActor in
            self.currentLocation = coord
            self.lastError = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.lastError = error
        }
    }
}
