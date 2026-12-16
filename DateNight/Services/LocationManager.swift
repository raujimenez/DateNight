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

    /// Home / start address from the Couple profile, used when there is no live location.
    var homeCoordinate: CLLocationCoordinate2D?

    /// Where route/drive-time calculations start: real location, then home address, then Dallas.
    var effectiveOrigin: CLLocationCoordinate2D {
        currentLocation ?? homeCoordinate ?? MapSearchService.defaultCoordinate
    }

    /// `effectiveOrigin` expressed as a `DateNightCore.GeoCoordinate`.
    var effectiveOriginGeo: GeoCoordinate {
        let coord = effectiveOrigin
        return GeoCoordinate(latitude: coord.latitude, longitude: coord.longitude)
    }

    /// True when `effectiveOrigin` is the Dallas default because location is denied or failed and no home address is set.
    var isUsingFallbackLocation: Bool {
        currentLocation == nil && homeCoordinate == nil && (isDeniedOrRestricted || lastError != nil)
    }

    /// True while the location permission prompt has not been answered yet.
    var isAwaitingPermission: Bool {
        currentLocation == nil && authorizationStatus == .notDetermined
    }

    var fallbackMessage: String {
        isDeniedOrRestricted
            ? "Location is off, so drive times start from downtown Dallas. Enable location in Settings or set a home address in Food & Us > Couple profile."
            : "Couldn't get your location, so drive times start from downtown Dallas. Set a home address in Food & Us > Couple profile."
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
