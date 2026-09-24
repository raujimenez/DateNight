import Foundation

public struct GeoCoordinate: Codable, Equatable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

public enum DiningProximityMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case nearEvent = "Near Event"
    case alongTheWay = "Along the Way"

    public var id: String { rawValue }
}

public enum RouteProximityEngine {
    /// Haversine distance in miles between two coordinates.
    public static func distanceMiles(from a: GeoCoordinate, to b: GeoCoordinate) -> Double {
        let earthRadiusMiles = 3958.8
        let dLat = (b.latitude - a.latitude) * .pi / 180.0
        let dLon = (b.longitude - a.longitude) * .pi / 180.0
        let lat1 = a.latitude * .pi / 180.0
        let lat2 = b.latitude * .pi / 180.0

        let sinLat = sin(dLat / 2.0)
        let sinLon = sin(dLon / 2.0)
        let h = sinLat * sinLat + cos(lat1) * cos(lat2) * sinLon * sinLon
        let c = 2.0 * atan2(sqrt(h), sqrt(max(0.0, 1.0 - h)))
        return earthRadiusMiles * c
    }

    /// Extra detour distance (in miles) if stopping at `stop` on the way from `origin` to `destination`.
    public static func detourMiles(
        from origin: GeoCoordinate,
        via stop: GeoCoordinate,
        to destination: GeoCoordinate
    ) -> Double {
        let direct = distanceMiles(from: origin, to: destination)
        let withStop = distanceMiles(from: origin, to: stop) + distanceMiles(from: stop, to: destination)
        return max(0.0, withStop - direct)
    }

    /// Samples `count` evenly spaced waypoints between `origin` and `destination` (excluding endpoints)
    /// to query MapKit for restaurants "along the way".
    public static func sampleCorridorPoints(
        from origin: GeoCoordinate,
        to destination: GeoCoordinate,
        count: Int = 3
    ) -> [GeoCoordinate] {
        guard count > 0 else { return [] }
        return (1...count).map { index in
            let t = Double(index) / Double(count + 1)
            return GeoCoordinate(
                latitude: origin.latitude + (destination.latitude - origin.latitude) * t,
                longitude: origin.longitude + (destination.longitude - origin.longitude) * t
            )
        }
    }

    /// Returns true if a restaurant satisfies either "Near Event" or "Along the Way" constraints.
    public static func isConvenient(
        candidate: GeoCoordinate,
        origin: GeoCoordinate?,
        event: GeoCoordinate,
        mode: DiningProximityMode,
        maxMiles: Double
    ) -> Bool {
        switch mode {
        case .nearEvent:
            return distanceMiles(from: candidate, to: event) <= maxMiles
        case .alongTheWay:
            guard let origin else {
                return distanceMiles(from: candidate, to: event) <= maxMiles
            }
            let detour = detourMiles(from: origin, via: candidate, to: event)
            let nearEvent = distanceMiles(from: candidate, to: event) <= maxMiles
            return detour <= maxMiles || nearEvent
        }
    }
}
