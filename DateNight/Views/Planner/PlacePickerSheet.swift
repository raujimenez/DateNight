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
    }

    private func starsRow(for value: Double) -> some View {
        HStack(spacing: 1.5) {
            ForEach(1...5, id: \.self) { index in
                let threshold = Double(index)
                let symbol: String = {
                    if value >= threshold - 0.2 {
                        return "star.fill"
                    } else if value >= threshold - 0.75 {
                        return "star.leadinghalf.filled"
                    } else {
                        return "star"
                    }
                }()
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.orange)
            }
        }
    }
}

/// In-memory cache for rendered storefront / satellite thumbnails so scrolling stays 120fps.
@MainActor
final class PlaceThumbnailCache {
    static let shared = PlaceThumbnailCache()
    private let cache = NSCache<NSString, UIImage>()

