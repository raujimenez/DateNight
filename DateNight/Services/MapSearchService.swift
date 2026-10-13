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

        if mode == .alongTheWay, let origin {
            let startCoord = CLLocationCoordinate2D(latitude: origin.latitude, longitude: origin.longitude)
            let endCoord = CLLocationCoordinate2D(latitude: event.latitude, longitude: event.longitude)
            let directMiles = RouteProximityEngine.distanceMiles(from: origin, to: event)

            if directMiles > 0.5 {
                let routeResult = await drivingRoute(from: startCoord, to: endCoord)
                actualRoute = routeResult.route
                if let route = actualRoute {
                    let sampled = Self.samplePolylinePoints(route: route, fractions: [0.12, 0.32, 0.52, 0.72, 0.92])
                    if !sampled.isEmpty {
                        routeSampleCoords = sampled.map { GeoCoordinate(latitude: $0.latitude, longitude: $0.longitude) }
                    }
                } else {
                    routeSampleCoords = RouteProximityEngine.sampleCorridorPoints(from: origin, to: event, count: 5)
                }
            }
        }

        let trimmedKey = googlePlacesAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            if let googleResults = try? await searchDiningWithGooglePlaces(
                query: query,
                origin: origin,
                event: event,
                mode: mode,
                maxMiles: maxMiles,
                actualRoute: actualRoute,
                sampleCenters: routeSampleCoords,
                apiKey: trimmedKey
            ), !googleResults.isEmpty {
                return googleResults
            }
        }

        // Expand corridor acceptance slightly so surrounding neighborhoods along the entire route are included
        let effectiveMaxMiles = mode == .alongTheWay ? max(maxMiles, 3.0) : maxMiles
        // MKLocalPointsOfInterestRequest supports radius up to 10,000 meters (~6.2 mi)
        let waypointRadiusMeters = min(9500.0, max(2400.0, effectiveMaxMiles * 1609.34))
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isGenericDiningQuery = trimmedQuery.isEmpty || trimmedQuery == "restaurant" || trimmedQuery == "restaurants" || trimmedQuery == "best local restaurant"

        var seenIds = Set<String>()
        var buckets: [[(place: PlaceCandidate, offRouteMiles: Double)]] = Array(repeating: [], count: max(1, routeSampleCoords.count))

        for (zoneIndex, center) in routeSampleCoords.enumerated() {
            let centerCoord = CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude)
            let mapItems: [MKMapItem]

            if isGenericDiningQuery {
                // MKLocalPointsOfInterestRequest strictly searches INSIDE (centerCoord, radius)
                // and NEVER biases back to the device's current GPS origin!
                let poiRequest = MKLocalPointsOfInterestRequest(center: centerCoord, radius: waypointRadiusMeters)
                poiRequest.pointOfInterestFilter = MKPointOfInterestFilter(including: [.restaurant, .cafe, .bakery])
                if let response = try? await MKLocalSearch(request: poiRequest).start() {
                    mapItems = response.mapItems
                } else {
                    continue
                }
            } else {
                let request = MKLocalSearch.Request()
                request.naturalLanguageQuery = query
                request.resultTypes = .pointOfInterest
                request.region = MKCoordinateRegion(
                    center: centerCoord,
                    latitudinalMeters: waypointRadiusMeters * 2,
                    longitudinalMeters: waypointRadiusMeters * 2
                )
                if #available(iOS 18.0, *) {
                    request.regionPriority = .required
                }
                if let response = try? await MKLocalSearch(request: request).start() {
                    mapItems = response.mapItems
                } else {
                    continue
                }
            }

            for item in mapItems {
                let coord = item.placemark.coordinate
                let geo = GeoCoordinate(latitude: coord.latitude, longitude: coord.longitude)
                let distToEvent = RouteProximityEngine.distanceMiles(from: geo, to: event)

                let offRouteMiles: Double
                let bucketIndex: Int

                if mode == .alongTheWay, let route = actualRoute {
                    let metric = Self.distanceToRoute(candidate: coord, route: route)
                    offRouteMiles = metric.distanceMiles
                    guard offRouteMiles <= effectiveMaxMiles else { continue }
                    // Assign to the route segment bucket (0..4) where this spot actually sits along the drive
                    bucketIndex = min(buckets.count - 1, max(0, Int(metric.progress * Double(buckets.count))))
                } else {
                    guard RouteProximityEngine.isConvenient(
                        candidate: geo,
                        origin: origin,
                        event: event,
                        mode: mode,
                        maxMiles: effectiveMaxMiles
                    ) else { continue }
                    offRouteMiles = origin.map { RouteProximityEngine.detourMiles(from: $0, via: geo, to: event) } ?? distToEvent
                    bucketIndex = min(zoneIndex, buckets.count - 1)
                }

                let name = item.name ?? "Restaurant"
                let address = Self.formatAddress(item.placemark)
                let id = "\(name.lowercased())|\(round(coord.latitude * 1000))|\(round(coord.longitude * 1000))"
                guard seenIds.insert(id).inserted else { continue }

                let candidate = PlaceCandidate(
                    id: id,
                    name: name,
                    category: item.pointOfInterestCategory?.rawValue
                        .replacingOccurrences(of: "MKPOICategory", with: "") ?? "Restaurant",
                    address: address,
                    latitude: coord.latitude,
                    longitude: coord.longitude,
                    phoneNumber: item.phoneNumber,
                    url: item.url,
                    distanceMiles: distToEvent,
                    detourMiles: mode == .alongTheWay ? offRouteMiles : nil,
                    isChain: RandomizerEngine.looksLikeChain(name)
                )
                buckets[bucketIndex].append((candidate, offRouteMiles))
            }
        }

        if mode == .alongTheWay {
            // Sort each corridor zone internally by closeness to the route, then round-robin interleave
            // across ALL 5 zones so results span the entire drive instead of clustering in one area!
            let sortedBuckets = buckets.map { zone in
                zone.sorted { $0.offRouteMiles < $1.offRouteMiles }.map(\.place)
            }
            return Self.interleaveBuckets(sortedBuckets, limit: 35)
        } else {
            return buckets
                .flatMap { $0 }
                .sorted { ($0.place.distanceMiles ?? 99) < ($1.place.distanceMiles ?? 99) }
                .map(\.place)
        }
    }

    /// Queries Google Places API (New) evenly across all route corridor zones (for Along the Way)
    /// or around the event (for Near Event), returning star ratings, review counts, and photos.
    private func searchDiningWithGooglePlaces(
        query: String,
        origin: GeoCoordinate?,
        event: GeoCoordinate,
        mode: DiningProximityMode,
        maxMiles: Double,
        actualRoute: MKRoute?,
        sampleCenters: [GeoCoordinate],
        apiKey: String
    ) async throws -> [PlaceCandidate] {
        guard let url = URL(string: "https://places.googleapis.com/v1/places:searchText") else { return [] }

        let centersToQuery: [GeoCoordinate] = mode == .alongTheWay
            ? sampleCenters
            : [event]
        let effectiveMaxMiles = mode == .alongTheWay ? max(maxMiles, 3.0) : maxMiles
        let radiusMeters = min(16000.0, max(2400.0, effectiveMaxMiles * 1609.34))
        let textQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "best local restaurant"
            : "\(query) restaurant"

        var seenIds = Set<String>()
        var buckets: [[PlaceCandidate]] = Array(repeating: [], count: max(1, centersToQuery.count))

        for (zoneIndex, center) in centersToQuery.enumerated() {
            let body: [String: Any] = [
                "textQuery": textQuery,
                "minRating": 4.0,
                "maxResultCount": 10,
                "locationBias": [
                    "circle": [
                        "center": [
                            "latitude": center.latitude,
                            "longitude": center.longitude
                        ],
                        "radius": radiusMeters
                    ]
                ]
            ]

            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(apiKey, forHTTPHeaderField: "X-Goog-Api-Key")
            request.setValue(
                "places.id,places.displayName,places.formattedAddress,places.location,places.rating,places.userRatingCount,places.priceLevel,places.primaryTypeDisplayName,places.photos",
                forHTTPHeaderField: "X-Goog-FieldMask"
            )
            request.httpBody = try JSONSerialization.data(withJSONObject: body)

            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let decoded = try? JSONDecoder().decode(GooglePlacesSearchResponse.self, from: data) else {
                continue
            }

            for place in (decoded.places ?? []) {
                guard let loc = place.location else { continue }
                let coord = CLLocationCoordinate2D(latitude: loc.latitude, longitude: loc.longitude)
                let geo = GeoCoordinate(latitude: loc.latitude, longitude: loc.longitude)
                let distToEvent = RouteProximityEngine.distanceMiles(from: geo, to: event)

                let offRouteMiles: Double
                let bucketIndex: Int
                if mode == .alongTheWay, let route = actualRoute {
                    let metric = Self.distanceToRoute(candidate: coord, route: route)
                    guard metric.distanceMiles <= effectiveMaxMiles else { continue }
                    offRouteMiles = metric.distanceMiles
                    bucketIndex = min(buckets.count - 1, max(0, Int(metric.progress * Double(buckets.count))))
                } else {
                    guard RouteProximityEngine.isConvenient(
                        candidate: geo,
                        origin: origin,
                        event: event,
                        mode: mode,
                        maxMiles: effectiveMaxMiles
                    ) else { continue }
                    offRouteMiles = origin.map { RouteProximityEngine.detourMiles(from: $0, via: geo, to: event) } ?? distToEvent
                    bucketIndex = min(zoneIndex, buckets.count - 1)
                }

                let name = place.displayName?.text ?? "Restaurant"
                let id = place.id ?? "\(name.lowercased())|\(loc.latitude)|\(loc.longitude)"
                guard seenIds.insert(id).inserted else { continue }

                var photoURL: URL?
                if let photoName = place.photos?.first?.name {
                    photoURL = URL(string: "https://places.googleapis.com/v1/\(photoName)/media?maxWidthPx=600&key=\(apiKey)")
                }

                buckets[bucketIndex].append(
                    PlaceCandidate(
                        id: id,
                        name: name,
                        category: place.primaryTypeDisplayName?.text ?? "Restaurant",
                        address: place.formattedAddress ?? "",
                        latitude: loc.latitude,
                        longitude: loc.longitude,
                        phoneNumber: nil,
                        url: nil,
                        distanceMiles: distToEvent,
                        detourMiles: mode == .alongTheWay ? offRouteMiles : nil,
                        isChain: RandomizerEngine.looksLikeChain(name),
                        rating: place.rating,
                        reviewCount: place.userRatingCount,
                        priceLevel: Self.formatPriceLevel(place.priceLevel),
                        photoURL: photoURL
                    )
                )
            }
        }

        if mode == .alongTheWay {
            let sortedBuckets = buckets.map { zone in
                zone.sorted { lhs, rhs in
                    let lR = lhs.rating ?? 0
                    let rR = rhs.rating ?? 0
                    if abs(lR - rR) >= 0.2 { return lR > rR }
                    return (lhs.detourMiles ?? 99) < (rhs.detourMiles ?? 99)
                }
            }
            return Self.interleaveBuckets(sortedBuckets, limit: 35)
        } else {
            return buckets.flatMap { $0 }.sorted { lhs, rhs in
                let lR = lhs.rating ?? 0
                let rR = rhs.rating ?? 0
                if abs(lR - rR) >= 0.2 { return lR > rR }
                return (lhs.distanceMiles ?? 99) < (rhs.distanceMiles ?? 99)
            }
        }
    }

    /// Round-robin interleaves items from each corridor zone bucket so places along the
    /// start, middle, and end of the route all appear near the top and across the map.
    private static func interleaveBuckets<T>(_ buckets: [[T]], limit: Int) -> [T] {
        var output: [T] = []
        let maxCount = buckets.map(\.count).max() ?? 0
        for row in 0..<maxCount {
            for bucket in buckets where row < bucket.count {
                output.append(bucket[row])
                if output.count >= limit { return output }
            }
        }
        return output
    }

    // MARK: - Actual Route Polyline Sampling & Distance-to-Corridor Math

    /// Samples coordinates at exact fractional distances (e.g. 22%, 45%, 68%, 88%) along an `MKRoute` polyline.
    private static func samplePolylinePoints(route: MKRoute, fractions: [Double]) -> [CLLocationCoordinate2D] {
        let polyline = route.polyline
        let count = polyline.pointCount
        guard count >= 2 else { return [] }

        let pts = polyline.points()
        var cumulative: [Double] = [0]
        var total: Double = 0
        for i in 1..<count {
            total += pts[i - 1].distance(to: pts[i])
            cumulative.append(total)
        }
        guard total > 0 else { return [] }

        return fractions.compactMap { frac in
            let target = total * min(max(frac, 0), 1)
            if let idx = cumulative.firstIndex(where: { $0 >= target }) {
                return pts[idx].coordinate
            }
            return pts[count - 1].coordinate
        }
    }

    /// Computes shortest distance (in miles) from `candidate` to the actual `MKRoute` polyline,
    /// plus fractional progress along the route (`0.0` = start, `1.0` = destination).
    private static func distanceToRoute(
        candidate: CLLocationCoordinate2D,
        route: MKRoute
    ) -> (distanceMiles: Double, progress: Double) {
        let polyline = route.polyline
        let count = polyline.pointCount
        guard count >= 2 else { return (99, 0) }

        let pts = polyline.points()
        let target = MKMapPoint(candidate)
        let strideStep = max(1, count / 120)

        var bestMeters = Double.greatestFiniteMagnitude
        var bestIndex = 0

        var idx = 0
        while idx < count {
            let d = target.distance(to: pts[idx])
            if d < bestMeters {
                bestMeters = d
                bestIndex = idx
            }
            idx += strideStep
        }
        let lastDist = target.distance(to: pts[count - 1])
        if lastDist < bestMeters {
            bestMeters = lastDist
            bestIndex = count - 1
        }

        let miles = bestMeters / 1609.34
        let progress = Double(bestIndex) / Double(max(1, count - 1))
        return (miles, progress)
    }

    private static func formatPriceLevel(_ raw: String?) -> String? {
        switch raw {
        case "PRICE_LEVEL_INEXPENSIVE": return "$"
        case "PRICE_LEVEL_MODERATE": return "$$"
        case "PRICE_LEVEL_EXPENSIVE": return "$$$"
        case "PRICE_LEVEL_VERY_EXPENSIVE": return "$$$$"
        default: return nil
        }
    }

    /// Search for local events, venues, or AMC theaters around a center coordinate.
    /// Uses Google Places API (New) for live star ratings & photos when an API key is configured;
    /// otherwise falls back cleanly to Apple MapKit (returning `[]` on Error 4).
    func searchPlaces(
        query: String,
        near center: CLLocationCoordinate2D,
        radiusMiles: Double = 15,
        googlePlacesAPIKey: String = ""
    ) async throws -> [PlaceCandidate] {
        let trimmedKey = googlePlacesAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            if let googleHits = try? await searchPlacesWithGooglePlaces(
                query: query,
                near: center,
                radiusMiles: radiusMiles,
                apiKey: trimmedKey
            ), !googleHits.isEmpty {
                return googleHits
            }
        }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .pointOfInterest
        let meters = radiusMiles * 1609.34
        request.region = MKCoordinateRegion(
            center: center,
            latitudinalMeters: meters * 2,
            longitudinalMeters: meters * 2
        )
        if #available(iOS 18.0, *) {
            request.regionPriority = .required
        }

        let response: MKLocalSearch.Response
        do {
            response = try await MKLocalSearch(request: request).start()
        } catch let error as MKError where error.code == .placemarkNotFound {
            return []
        }

        let originGeo = GeoCoordinate(latitude: center.latitude, longitude: center.longitude)

        return response.mapItems.map { item in
            let coord = item.placemark.coordinate
            let geo = GeoCoordinate(latitude: coord.latitude, longitude: coord.longitude)
            let name = item.name ?? query
            let address = Self.formatAddress(item.placemark)
            let id = "\(name.lowercased())|\(round(coord.latitude * 1000))|\(round(coord.longitude * 1000))"

            return PlaceCandidate(
                id: id,
                name: name,
                category: item.pointOfInterestCategory?.rawValue
                    .replacingOccurrences(of: "MKPOICategory", with: "") ?? "Venue",
                address: address,
                latitude: coord.latitude,
                longitude: coord.longitude,
                phoneNumber: item.phoneNumber,
                url: item.url,
                distanceMiles: RouteProximityEngine.distanceMiles(from: originGeo, to: geo),
                detourMiles: nil,
                isChain: RandomizerEngine.looksLikeChain(name)
            )
        }
    }

    private func searchPlacesWithGooglePlaces(
        query: String,
        near center: CLLocationCoordinate2D,
        radiusMiles: Double,
        apiKey: String
    ) async throws -> [PlaceCandidate] {
        guard let url = URL(string: "https://places.googleapis.com/v1/places:searchText") else { return [] }
        let radiusMeters = min(50000.0, max(2000.0, radiusMiles * 1609.34))

        let body: [String: Any] = [
            "textQuery": query,
            "maxResultCount": 16,
            "locationBias": [
                "circle": [
                    "center": [
                        "latitude": center.latitude,
                        "longitude": center.longitude
                    ],
                    "radius": radiusMeters
                ]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "X-Goog-Api-Key")
        request.setValue(
            "places.id,places.displayName,places.formattedAddress,places.location,places.rating,places.userRatingCount,places.priceLevel,places.primaryTypeDisplayName,places.photos",
            forHTTPHeaderField: "X-Goog-FieldMask"
        )
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return []
        }

        let originGeo = GeoCoordinate(latitude: center.latitude, longitude: center.longitude)
        let decoded = try JSONDecoder().decode(GooglePlacesSearchResponse.self, from: data)

        return (decoded.places ?? []).compactMap { place in
            guard let loc = place.location else { return nil }
            let geo = GeoCoordinate(latitude: loc.latitude, longitude: loc.longitude)
            let name = place.displayName?.text ?? query
            var photoURL: URL?
            if let photoName = place.photos?.first?.name {
                photoURL = URL(string: "https://places.googleapis.com/v1/\(photoName)/media?maxWidthPx=600&key=\(apiKey)")
            }

            return PlaceCandidate(
                id: place.id ?? "\(name.lowercased())|\(loc.latitude)|\(loc.longitude)",
                name: name,
                category: place.primaryTypeDisplayName?.text ?? "Venue",
                address: place.formattedAddress ?? "",
                latitude: loc.latitude,
                longitude: loc.longitude,
                phoneNumber: nil,
                url: nil,
                distanceMiles: RouteProximityEngine.distanceMiles(from: originGeo, to: geo),
                detourMiles: nil,
                isChain: RandomizerEngine.looksLikeChain(name),
                rating: place.rating,
                reviewCount: place.userRatingCount,
                priceLevel: Self.formatPriceLevel(place.priceLevel),
                photoURL: photoURL
            )
        }
    }

    /// Loads a curated mix of nearby date-night events/activities (live music, bowling,
    /// cocktail bars, arcades, comedy) without hitting MapKit's multi-word Error 4 trap.
    func searchMixedEvents(
        near center: CLLocationCoordinate2D,
        radiusMiles: Double = 15,
        googlePlacesAPIKey: String = ""
    ) async -> [PlaceCandidate] {
        let starterQueries = ["live music", "bowling", "cocktail bar", "arcade", "comedy"]
        var seen = Set<String>()
        var combined: [PlaceCandidate] = []

        for q in starterQueries {
            if let hits = try? await searchPlaces(
                query: q,
                near: center,
                radiusMiles: radiusMiles,
                googlePlacesAPIKey: googlePlacesAPIKey
            ) {
                for place in hits.prefix(6) where seen.insert(place.id).inserted {
                    combined.append(place)
                }
            }
        }

        return combined.sorted { lhs, rhs in
            if let lR = lhs.rating, let rR = rhs.rating, abs(lR - rR) >= 0.2 {
                return lR > rR
            }
            return (lhs.distanceMiles ?? 99) < (rhs.distanceMiles ?? 99)
        }
    }

    /// Calculates real driving route + ETA minutes using Apple MapKit `MKDirections`.
    func drivingRoute(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D
    ) async -> (route: MKRoute?, minutes: Int) {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end))
        request.transportType = .automobile

        do {
            let response = try await MKDirections(request: request).calculate()
            if let route = response.routes.first {
                let mins = max(1, Int(ceil(route.expectedTravelTime / 60.0)))
                return (route, mins)
            }
        } catch {
            // Fallback to distance-based estimate if offline/simulator routing fails
            let miles = RouteProximityEngine.distanceMiles(
                from: GeoCoordinate(latitude: start.latitude, longitude: start.longitude),
                to: GeoCoordinate(latitude: end.latitude, longitude: end.longitude)
            )
            return (nil, max(5, Int(ceil(miles * 2.2))))
        }
        return (nil, 15)
    }

    private static func formatAddress(_ placemark: MKPlacemark) -> String {
        [
            placemark.subThoroughfare,
            placemark.thoroughfare,
            placemark.locality,
            placemark.administrativeArea
        ]
        .compactMap { $0 }
        .joined(separator: " ")
    }
}

// MARK: - Google Places API (New) DTOs

private struct GooglePlacesSearchResponse: Decodable {
    let places: [GooglePlaceItem]?
}

private struct GooglePlaceItem: Decodable {
    struct DisplayName: Decodable { let text: String }
    struct LatLng: Decodable { let latitude: Double; let longitude: Double }
    struct Photo: Decodable { let name: String }

    let id: String?
    let displayName: DisplayName?
    let formattedAddress: String?
    let location: LatLng?
    let rating: Double?
    let userRatingCount: Int?
    let priceLevel: String?
    let primaryTypeDisplayName: DisplayName?
    let photos: [Photo]?
}
