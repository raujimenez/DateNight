import SwiftUI
import MapKit
import UIKit
import DateNightCore

enum PlacePickerMode {
    case eventFinder
    case diningRandomizer
    case amcTheaterFinder
}

enum PickerPresentationStyle: String, CaseIterable, Identifiable {
    case list = "List"
    case map = "Map"

    var id: String { rawValue }
}

/// Visual 5-star rating view used across Event Finder cards, Restaurant cards, and Map pin popups.
struct StarRatingBadge: View {
    let rating: Double?
    let reviewCount: Int?
    let coupleStars: Int?
    let googleMapsURL: URL?

