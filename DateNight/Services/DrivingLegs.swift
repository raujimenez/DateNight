import MapKit

/// Result of routing origin -> first stop (-> second stop).
struct DrivingLegs {
    var leg1Route: MKRoute?
    var driveToFirstMinutes: Int?
    var leg2Route: MKRoute?
    var driveBetweenMinutes: Int?
}

extension MapSearchService {
    /// Shared route recalculation used by the planner and movie views.
    /// Fields are nil when the corresponding stop is missing, so callers keep their previous values.
    func drivingLegs(from origin: CLLocationCoordinate2D,
                     first: CLLocationCoordinate2D?,
                     second: CLLocationCoordinate2D?) async -> DrivingLegs {
        var legs = DrivingLegs()
        guard let first else { return legs }
        let r1 = await drivingRoute(from: origin, to: first)
        legs.leg1Route = r1.route
        legs.driveToFirstMinutes = r1.minutes
        if let second {
            let r2 = await drivingRoute(from: first, to: second)
            legs.leg2Route = r2.route
            legs.driveBetweenMinutes = r2.minutes
        }
        return legs
    }
}
