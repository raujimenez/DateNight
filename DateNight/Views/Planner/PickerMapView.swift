import SwiftUI
import MapKit
import DateNightCore

/// Interactive map presentation of the place picker (framing, pins, selected-place card).
struct PickerMapView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LocationManager.self) private var locationManager
    let mode: PlacePickerMode
    let eventCoordinate: GeoCoordinate?
    let eventName: String?
    let proximityMode: DiningProximityMode
    let isLoading: Bool
    let corridorRoute: MKRoute?
    let displayedResults: [PlaceCandidate]
    @Binding var mapCameraPosition: MapCameraPosition
    @Binding var visibleMapCenter: CLLocationCoordinate2D?
    @Binding var selectedMapPlace: PlaceCandidate?
    @Binding var didPanMap: Bool
    let reviewFor: (PlaceCandidate) -> FoodReview?
    let runSearch: (CLLocationCoordinate2D?) async -> Void
    let fitMap: (_ animated: Bool) -> Void
    let onSelect: (PlaceCandidate) -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            Map(position: $mapCameraPosition) {
                if let userLoc = locationManager.currentLocation {
                    Annotation("You", coordinate: userLoc) {
                        Circle()
                            .fill(.blue)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                    }
                }

                // In Dining mode, show the Selected Event anchor pin + along-the-way corridor route!
                if mode == .diningRandomizer, let eventGeo = eventCoordinate {
                    let eventCoord = CLLocationCoordinate2D(latitude: eventGeo.latitude, longitude: eventGeo.longitude)
                    Annotation(eventName ?? "Selected Event", coordinate: eventCoord) {
                        VStack(spacing: 2) {
                            ZStack {
                                Circle()
                                    .fill(Color.purple)
                                    .frame(width: 36, height: 36)
                                Image(systemName: "sparkles")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            Text(eventName ?? "Event")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                    }

                    if proximityMode == .alongTheWay, let corridorRoute {
                        MapPolyline(corridorRoute.polyline)
                            .stroke(DateNightTheme.rose.opacity(0.75), lineWidth: 4)
                    }
                }

                ForEach(displayedResults) { place in
                    Annotation(place.name, coordinate: place.coordinate) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.35)) {
                                selectedMapPlace = place
                                // Smoothly pan map over to center on the tapped pin
                                mapCameraPosition = .region(
                                    MKCoordinateRegion(
                                        center: place.coordinate,
                                        latitudinalMeters: 2800,
                                        longitudinalMeters: 2800
                                    )
                                )
                            }
                        } label: {
                            let isSelected = selectedMapPlace?.id == place.id
                            VStack(spacing: 2) {
                                ZStack {
                                    Circle()
                                        .fill(isSelected ? DateNightTheme.rose : DateNightTheme.indigo)
                                        .frame(width: isSelected ? 40 : 32, height: isSelected ? 40 : 32)
                                    Image(systemName: mode == .diningRandomizer ? "fork.knife" : "sparkles")
                                        .font(.system(size: isSelected ? 17 : 13, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                                if let rating = place.rating {
                                    Text(String(format: "★ %.1f", rating))
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(.ultraThinMaterial, in: Capsule())
                                }
                            }
                            .shadow(radius: 4)
                        }
                    }
                }
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                visibleMapCenter = context.region.center
                didPanMap = true
            }
            .mapControls {
                MapUserLocationButton()
                MapCompass()
            }
            .overlay(alignment: .top) {
                HStack(spacing: 8) {
                    if mode == .diningRandomizer, eventCoordinate != nil {
                        Button {
                            didPanMap = false
                            fitMap(true)
                        } label: {
                            Label(
                                proximityMode == .alongTheWay ? "Fit Route" : "Center on Event",
                                systemImage: proximityMode == .alongTheWay ? "point.topleft.down.to.point.bottomright.curvepath" : "scope"
                            )
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            .shadow(radius: 4)
                        }
                    }

                    if didPanMap || isLoading {
                        Button {
                            didPanMap = false
                            Task { await runSearch(visibleMapCenter) }
                        } label: {
                            HStack(spacing: 6) {
                                if isLoading {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "magnifyingglass")
                                }
                                Text(isLoading ? "Searching..." : "Search This Area")
                                    .font(.caption.bold())
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().strokeBorder(DateNightTheme.rose.opacity(0.4), lineWidth: 1))
                            .shadow(radius: 4)
                        }
                    }
                }
                .padding(.top, 12)
            }

            // Selected Pin Popup Card (with Thumbnail + Star Ratings on BOTH Event & Dinner places!)
            if let place = selectedMapPlace {
                let rev = reviewFor(place)
                GlassCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 12) {
                            PlaceThumbnailView(place: place, size: CGSize(width: 68, height: 68), cornerRadius: 12)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(place.name)
                                    .font(.headline.bold())
                                    .lineLimit(1)

                                StarRatingBadge(
                                    rating: place.rating,
                                    reviewCount: place.reviewCount,
                                    coupleStars: rev?.partnerStars ?? rev?.yourStars,
                                    googleMapsURL: place.googleMapsURL
                                )

                                HStack(spacing: 8) {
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
                                    if let detour = place.detourMiles, mode == .diningRandomizer, proximityMode == .alongTheWay {
                                        Text(String(format: "%.1f mi off route", detour))
                                            .font(.caption2.bold())
                                            .foregroundStyle(.green)
                                    } else if let dist = place.distanceMiles {
                                        Text(String(format: "%.1f mi", dist))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Text(place.address)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                selectedMapPlace = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                        }

                        HStack(spacing: 10) {
                            if let gmaps = place.googleMapsURL {
                                Link(destination: gmaps) {
                                    Label("Google Maps", systemImage: "map.fill")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }

                            if mode == .diningRandomizer {
                                Button {
                                    place.openTikTokReviews()
                                } label: {
                                    Label("TikTok", systemImage: "play.rectangle.fill")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .tint(.pink)
                                .controlSize(.small)
                            }

                            Spacer()

                            Button("Pick Spot") {
                                onSelect(place)
                                dismiss()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(DateNightTheme.rose)
                            .controlSize(.small)
                        }
                    }
                }
                .padding(14)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}
