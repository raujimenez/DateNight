import Foundation
import MapKit
import DateNightCore

@MainActor
final class MapSearchService {
    /// Default fallback region (Dallas, TX) if Simulator has no simulated location set.
    static let defaultCoordinate = CLLocationCoordinate2D(latitude: 32.7767, longitude: -96.7970)

    /// Search for restaurants either near the event OR truly along the actual driving `MKRoute`
    /// polyline from `origin` to `event`. Uses Google Places API (New) when an API key is set,
    /// otherwise falls back cleanly to Apple MapKit search along real road waypoints.
    func searchDining(
        query: String = "restaurants",
        origin: GeoCoordinate?,
        event: GeoCoordinate,
        mode: DiningProximityMode,
        maxMiles: Double,
        googlePlacesAPIKey: String = ""
    ) async throws -> [PlaceCandidate] {
        // Compute the real driving route when in Along-the-Way mode so we search 5 balanced zones
        // evenly spanning the entire drive from Start -> Event.
        var actualRoute: MKRoute? = nil
        var routeSampleCoords: [GeoCoordinate] = [event]

