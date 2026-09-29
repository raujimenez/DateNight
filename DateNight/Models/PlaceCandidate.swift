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

