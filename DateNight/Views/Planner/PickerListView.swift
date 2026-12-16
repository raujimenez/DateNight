import SwiftUI
import MapKit
import DateNightCore

/// List presentation of the place picker (random pick card, filters, result rows).
struct PickerListView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(APIKeySettings.self) private var apiKeys
    let mode: PlacePickerMode
    let proximityMode: DiningProximityMode
    let isLoading: Bool
    let errorMessage: String?
    let displayedResults: [PlaceCandidate]
    @Binding var presentationStyle: PickerPresentationStyle
    @Binding var mapCameraPosition: MapCameraPosition
    @Binding var selectedMapPlace: PlaceCandidate?
    @Binding var newSpotsOnly: Bool
    @Binding var localOnly: Bool
    @Binding var skippedInSession: Set<String>
    @Binding var featuredRandomPick: PlaceCandidate?
    @Binding var spinCount: Int
    let reviewFor: (PlaceCandidate) -> FoodReview?
    let spinRandomizer: () -> Void
    let onSelect: (PlaceCandidate) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if mode == .diningRandomizer {
                    VStack(spacing: 12) {
                        HStack(spacing: 8) {
                            Toggle("New Spots", isOn: $newSpotsOnly)
                                .toggleStyle(.button)
                                .font(.caption.weight(.semibold))
                                .tint(DateNightTheme.rose)
                            Toggle("Local Gems", isOn: $localOnly)
                                .toggleStyle(.button)
                                .font(.caption.weight(.semibold))
                                .tint(.orange)
                            Spacer()
                            Button {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) {
                                    spinCount += 1
                                    spinRandomizer()
                                }
                            } label: {
                                Label("Spin", systemImage: "dice.fill")
                                    .font(.subheadline.bold())
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(DateNightTheme.rose)
                            .disabled(displayedResults.isEmpty)
                        }

                        if let pick = featuredRandomPick {
                            let rev = reviewFor(pick)
                            GlassCard {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Label("RANDOM PICK", systemImage: "sparkles")
                                            .font(.caption2.weight(.heavy))
                                            .tracking(0.8)
                                            .foregroundStyle(DateNightTheme.rose)
                                        Spacer()
                                        Button("Re-spin") {
                                            withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) {
                                                skippedInSession.insert(pick.id)
                                                spinCount += 1
                                                spinRandomizer()
                                            }
                                        }
                                        .font(.caption.bold())
                                        .foregroundStyle(DateNightTheme.indigo)
                                    }

                                    HStack(spacing: 12) {
                                        PlaceThumbnailView(place: pick, size: CGSize(width: 82, height: 82), cornerRadius: 14)

                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(pick.name)
                                                .font(.title3.bold())
                                                .lineLimit(2)

                                            StarRatingBadge(
                                                rating: pick.rating,
                                                reviewCount: pick.reviewCount,
                                                coupleStars: rev?.partnerStars ?? rev?.yourStars,
                                                googleMapsURL: pick.googleMapsURL
                                            )

                                            Text(pick.estimatedCostForTwo)
                                                .font(.caption.bold())
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(Color.green.opacity(0.14), in: Capsule())
                                                .foregroundStyle(.green)
                                        }
                                    }

                                    Text(pick.address)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)

                                    HStack(spacing: 10) {
                                        if let gmaps = pick.googleMapsURL {
                                            Link(destination: gmaps) {
                                                Label("Google Maps", systemImage: "map.fill")
                                                    .font(.caption.weight(.semibold))
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                        }
                                        Button {
                                            pick.openTikTokReviews()
                                        } label: {
                                            Label("TikTok", systemImage: "play.rectangle.fill")
                                                .font(.caption.weight(.semibold))
                                        }
                                        .buttonStyle(.bordered)
                                        .tint(.pink)
                                        .controlSize(.small)

                                        Spacer()
                                        Button("Use Spot") {
                                            onSelect(pick)
                                            dismiss()
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .tint(DateNightTheme.rose)
                                        .controlSize(.small)
                                    }
                                }
                            }
                            .id(pick.id)
                            .transition(.asymmetric(insertion: .scale(scale: 0.94).combined(with: .opacity), removal: .opacity))
                        }
                    }
                    .padding(.horizontal, 16)
                }

                if apiKeys.googlePlacesAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "star.circle.fill")
                            .foregroundStyle(.orange)
                        Text("Tip: Add a free Google Places API key in the Couple tab to display live Google star ratings & photos on all events and restaurants.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 16)
                }

                if isLoading {
                    GlassCard {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Searching nearby places...")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 16)
                } else if let errorMessage {
                    GlassCard {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.subheadline)
                    }
                    .padding(.horizontal, 16)
                } else if displayedResults.isEmpty {
                    ContentUnavailableView(
                        "No spots found yet",
                        systemImage: "magnifyingglass",
                        description: Text("Try a category chip above, switch to Map to browse another neighborhood, or widen your distance.")
                    )
                    .padding(.top, 32)
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(displayedResults) { place in
                            let rev = reviewFor(place)
                            GlassCard {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(alignment: .top, spacing: 12) {
                                        PlaceThumbnailView(place: place, size: CGSize(width: 76, height: 76), cornerRadius: 14)

                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                Text(place.name)
                                                    .font(.headline.bold())
                                                    .lineLimit(1)
                                                if let sentiment = rev?.partnerSentiment {
                                                    Text(sentiment.rawValue)
                                                        .font(.caption2.bold())
                                                        .padding(.horizontal, 7)
                                                        .padding(.vertical, 2)
                                                        .background(DateNightTheme.rose.opacity(0.16), in: Capsule())
                                                        .foregroundStyle(DateNightTheme.rose)
                                                }
                                            }

                                            // Star ratings on BOTH Event Finder & Dinner cards!
                                            StarRatingBadge(
                                                rating: place.rating,
                                                reviewCount: place.reviewCount,
                                                coupleStars: rev?.partnerStars ?? rev?.yourStars,
                                                googleMapsURL: place.googleMapsURL
                                            )

                                            HStack(spacing: 6) {
                                                if let price = place.priceLevel {
                                                    Text(price)
                                                        .font(.caption.bold())
                                                        .foregroundStyle(.green)
                                                }
                                                if mode == .diningRandomizer {
                                                    Text(place.estimatedCostForTwo)
                                                        .font(.caption2.bold())
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(Color.green.opacity(0.14), in: Capsule())
                                                        .foregroundStyle(.green)
                                                }
                                                Text(place.category)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }

                                            Text(place.address)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }

                                        Spacer(minLength: 4)

                                        VStack(alignment: .trailing, spacing: 6) {
                                            if let detour = place.detourMiles, mode == .diningRandomizer, proximityMode == .alongTheWay {
                                                Text(String(format: "%.1f mi off", detour))
                                                    .font(.caption2.bold().monospacedDigit())
                                                    .foregroundStyle(.green)
                                            } else if let dist = place.distanceMiles {
                                                Text(String(format: "%.1f mi", dist))
                                                    .font(.caption2.bold().monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                            }

                                            Button("Pick") {
                                                onSelect(place)
                                                dismiss()
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .tint(DateNightTheme.rose)
                                            .controlSize(.small)
                                        }
                                    }

                                    HStack(spacing: 14) {
                                        if let gmaps = place.googleMapsURL {
                                            Link(destination: gmaps) {
                                                Label("Google Maps", systemImage: "map.fill")
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(DateNightTheme.indigo)
                                            }
                                        }
                                        if mode == .diningRandomizer {
                                            Button {
                                                place.openTikTokReviews()
                                            } label: {
                                                Label("TikTok App", systemImage: "play.rectangle.fill")
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(DateNightTheme.rose)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        Button {
                                            selectedMapPlace = place
                                            withAnimation(.snappy) {
                                                presentationStyle = .map
                                                mapCameraPosition = .region(
                                                    MKCoordinateRegion(
                                                        center: place.coordinate,
                                                        latitudinalMeters: 2800,
                                                        longitudinalMeters: 2800
                                                    )
                                                )
                                            }
                                        } label: {
                                            Label("Show on Map", systemImage: "mappin.and.ellipse")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.blue)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.top, 2)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 10)
        }
    }
}
