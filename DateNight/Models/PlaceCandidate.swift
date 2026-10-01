import Foundation
import MapKit
import UIKit
import DateNightCore

struct PlaceCandidate: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let category: String
    let address: String
    let latitude: Double
    let longitude: Double
    let phoneNumber: String?
    let url: URL?
    let distanceMiles: Double?
    let detourMiles: Double?
    let isChain: Bool
    var isCustomParkingPin: Bool = false
    var rating: Double? = nil
    var reviewCount: Int? = nil
    var priceLevel: String? = nil
    var photoURL: URL? = nil

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var geoCoordinate: GeoCoordinate {
        GeoCoordinate(latitude: latitude, longitude: longitude)
    }

    /// Estimated dinner cost for two people (tax & tip included), derived from Google Places
    /// price tier when available or inferred cleanly from cuisine/category.
    var estimatedCostForTwo: String {
        if let priceLevel {
            switch priceLevel {
            case "$": return "~$25–$40 for 2"
            case "$$": return "~$50–$80 for 2"
            case "$$$": return "~$95–$145 for 2"
            case "$$$$": return "~$160+ for 2"
            default: break
            }
        }

        let text = "\(name) \(category)".lowercased()
        if text.contains("steak") || text.contains("chophouse") || text.contains("omakase") || text.contains("fine") {
            return "~$110–$170 for 2"
        }
        if text.contains("sushi") || text.contains("italian") || text.contains("tapas") || text.contains("seafood") || text.contains("wine") || text.contains("bistro") {
            return "~$65–$100 for 2"
        }
        if text.contains("taco") || text.contains("ramen") || text.contains("burger") || text.contains("pho") || text.contains("pizza") || text.contains("bbq") || text.contains("cafe") || text.contains("bakery") || text.contains("boba") || text.contains("dessert") {
            return "~$30–$50 for 2"
        }
        return "~$45–$75 for 2"
    }

    func withCustomParkingPin(_ newCoordinate: CLLocationCoordinate2D) -> PlaceCandidate {
        PlaceCandidate(
            id: id,
            name: name,
            category: category,
            address: address,
            latitude: newCoordinate.latitude,
            longitude: newCoordinate.longitude,
            phoneNumber: phoneNumber,
            url: url,
            distanceMiles: distanceMiles,
            detourMiles: detourMiles,
            isChain: isChain,
            isCustomParkingPin: true,
            rating: rating,
            reviewCount: reviewCount,
            priceLevel: priceLevel,
            photoURL: photoURL
        )
    }

    /// Opens turn-by-turn directions in Apple Maps.
    func openInAppleMaps() {
        let placemark = MKPlacemark(coordinate: coordinate)
        let mapItem = MKMapItem(placemark: placemark)
        mapItem.name = isCustomParkingPin ? "\(name) (Parking)" : name
        mapItem.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
        ])
    }

    func toMapItem() -> MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = isCustomParkingPin ? "\(name) (Parking)" : name
        return item
    }

    /// Opens a multi-stop driving route (Current Location -> Stop 1 -> Stop 2) in Apple Maps.
    @MainActor
    static func openMultiStopInAppleMaps(first: PlaceCandidate?, second: PlaceCandidate?) {
        let stops = [first, second].compactMap { $0 }
        guard !stops.isEmpty else { return }
        if stops.count == 1 {
            stops[0].openInAppleMaps()
            return
        }
        let items = [MKMapItem.forCurrentLocation()] + stops.map { $0.toMapItem() }
        MKMapItem.openMaps(with: items, launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
        ])
    }

    /// Opens a multi-stop driving route (Current Location -> Stop 1 -> Stop 2) in Google Maps.
    @MainActor
    static func openMultiStopInGoogleMaps(first: PlaceCandidate?, second: PlaceCandidate?) {
        let stops = [first, second].compactMap { $0 }
        guard !stops.isEmpty else { return }

        let urlString: String
        if stops.count == 1 {
            let dest = stops[0]
            urlString = "https://www.google.com/maps/dir/?api=1&destination=\(dest.latitude),\(dest.longitude)&travelmode=driving"
        } else {
            let wp = stops[0]
            let dest = stops[1]
            urlString = "https://www.google.com/maps/dir/?api=1&waypoints=\(wp.latitude),\(wp.longitude)&destination=\(dest.latitude),\(dest.longitude)&travelmode=driving"
        }

        if let url = URL(string: urlString) {
            UIApplication.shared.open(url)
        }
    }

    /// Direct Google Street View link as a fallback if Apple Look Around has no imagery for a spot.
    var googleStreetViewURL: URL? {
        URL(string: "https://www.google.com/maps/@?api=1&map_action=pano&viewpoint=\(latitude),\(longitude)")
    }

    /// Opens this place directly in Google Maps (app if installed, otherwise web) for photos & reviews.
    var googleMapsURL: URL? {
        let query = "\(name) \(address)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name
        return URL(string: "https://www.google.com/maps/search/?api=1&query=\(query)")
    }

    /// Opens turn-by-turn driving directions directly in Google Maps.
    var googleMapsDirectionsURL: URL? {
        URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(latitude),\(longitude)&travelmode=driving")
    }

    /// Search string for TikTok food reviews of this spot.
    var tiktokSearchQuery: String {
        let city = address.split(separator: " ").dropFirst(2).joined(separator: " ")
        return "\(name) \(city) food review".trimmingCharacters(in: .whitespaces)
    }

    /// Web fallback URL for TikTok search.
    var tiktokReviewsURL: URL? {
        let encoded = tiktokSearchQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name
        return URL(string: "https://www.tiktok.com/search?q=\(encoded)")
    }

    /// Launches the native TikTok iOS app directly (copying the search query to the clipboard
    /// as a backup since TikTok's iOS custom URL scheme ignores keyword parameters on some versions).
    @MainActor
    func openTikTokReviews() {
        UIPasteboard.general.string = tiktokSearchQuery
        let encoded = tiktokSearchQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? name

        let candidates: [URL?] = [
            URL(string: "snssdk1233://search?keyword=\(encoded)"),
            URL(string: "snssdk1233://"),
            URL(string: "tiktok://"),
            tiktokReviewsURL
        ]

        for url in candidates.compactMap({ $0 }) {
            if url.scheme == "https" || UIApplication.shared.canOpenURL(url) {
                UIApplication.shared.open(url)
                return
            }
        }
    }
}

enum EventFinderCategory: String, CaseIterable, Identifiable {
    case liveMusic = "Live Music"
    case comedy = "Comedy Club"
    case cocktailBar = "Cocktail Bar"
    case escapeRoom = "Escape Room"
    case bowling = "Bowling"
    case miniGolf = "Mini Golf"
    case arcade = "Arcade Bar"
    case jazzLounge = "Jazz Lounge"
    case artGallery = "Art Gallery"
    case museum = "Museum"
    case potteryPaint = "Pottery & Paint"
    case axeThrowing = "Axe Throwing"
    case topgolf = "Golf & Games"
    case breweryWinery = "Brewery & Wine"
    case dessertBoba = "Dessert & Boba"
    case botanicalGarden = "Botanical Garden"
    case nightMarket = "Boardwalk & Plaza"
    case movies = "AMC Theatre"

    var id: String { rawValue }

    var searchQuery: String {
        switch self {
        case .comedy: return "comedy"
        case .jazzLounge: return "jazz"
        case .potteryPaint: return "pottery"
        case .topgolf: return "Topgolf"
        case .breweryWinery: return "brewery"
        case .dessertBoba: return "dessert"
        case .nightMarket: return "park"
        default: return rawValue
        }
    }

    var icon: String {
        switch self {
        case .liveMusic: return "music.mic"
        case .comedy: return "theatermasks"
        case .cocktailBar: return "wineglass"
        case .escapeRoom: return "key.fill"
        case .bowling: return "figure.bowling"
        case .miniGolf: return "figure.golf"
        case .arcade: return "gamecontroller"
        case .jazzLounge: return "music.note"
        case .artGallery: return "paintpalette"
        case .museum: return "building.columns"
        case .potteryPaint: return "paintbrush"
        case .axeThrowing: return "target"
        case .topgolf: return "flag.fill"
        case .breweryWinery: return "mug.fill"
        case .dessertBoba: return "cup.and.saucer.fill"
        case .botanicalGarden: return "leaf.fill"
        case .nightMarket: return "sparkles"
        case .movies: return "film"
        }
    }
}
