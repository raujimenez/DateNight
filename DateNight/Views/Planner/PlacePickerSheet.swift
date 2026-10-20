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

    var body: some View {
        if let rating {
            HStack(spacing: 3) {
                starsRow(for: rating)
                Text(String(format: "%.1f", rating))
                    .font(.caption.bold().monospacedDigit())
                if let reviewCount {
                    Text("(\(reviewCount))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        } else if let coupleStars {
            HStack(spacing: 3) {
                starsRow(for: Double(coupleStars))
                Text("Your Log")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(DateNightTheme.rose)
            }
        } else if let googleMapsURL {
            Link(destination: googleMapsURL) {
                HStack(spacing: 4) {
                    HStack(spacing: 1.5) {
                        ForEach(1...5, id: \.self) { _ in
                            Image(systemName: "star")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.orange.opacity(0.65))
                        }
                    }
                    Text("Add Google Key for live ★")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
