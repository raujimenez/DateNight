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
