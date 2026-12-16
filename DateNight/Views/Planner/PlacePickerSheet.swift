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

    func image(for key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func store(_ image: UIImage, for key: String) {
        cache.setObject(image, forKey: key as NSString)
    }
}

/// Renders a real picture on every card:
/// 1) Real Google Maps food/spot photo when a Google Places key is active;
/// 2) Free Apple Look Around storefront photo when available;
/// 3) Crisp aerial Satellite snapshot of the spot so no card is ever blank.
struct PlaceThumbnailView: View {
    let place: PlaceCandidate
    var size: CGSize = CGSize(width: 76, height: 76)
    var cornerRadius: CGFloat = 14

    @State private var snapshotImage: UIImage?
    @State private var isLoading = false

    private var cacheKey: String {
        "\(place.id)-\(Int(size.width))x\(Int(size.height))"
    }

    var body: some View {
        Group {
            if let photoURL = place.photoURL {
                AsyncImage(url: photoURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        fallbackSnapshotView
                    }
                }
            } else {
                fallbackSnapshotView
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var fallbackSnapshotView: some View {
        ZStack {
            if let snapshotImage {
                Image(uiImage: snapshotImage)
                    .resizable()
                    .scaledToFill()
            } else {
                DateNightTheme.rose.opacity(0.10)
                if isLoading {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task(id: cacheKey) {
            await loadFreeMapKitPhoto()
        }
    }

    private func loadFreeMapKitPhoto() async {
        if let cached = PlaceThumbnailCache.shared.image(for: cacheKey) {
            snapshotImage = cached
            return
        }
        isLoading = true
        defer { isLoading = false }

        // 1. Try real Apple Look Around street-level storefront photo (static UIImage, zero Metal overhead)
        let coord = place.coordinate
        let lookAroundRequest = MKLookAroundSceneRequest(coordinate: coord)
        if let scene = try? await lookAroundRequest.scene {
            let options = MKLookAroundSnapshotter.Options()
            options.size = CGSize(width: size.width * 2, height: size.height * 2)
            let snapshotter = MKLookAroundSnapshotter(scene: scene, options: options)
            if let snap = try? await snapshotter.snapshot {
                PlaceThumbnailCache.shared.store(snap.image, for: cacheKey)
                snapshotImage = snap.image
                return
            }
        }

        if Task.isCancelled { return }

        // 2. Guaranteed fallback: crisp close-up aerial Satellite photo of the venue/spot
        let mapOptions = MKMapSnapshotter.Options()
        mapOptions.region = MKCoordinateRegion(
            center: coord,
            latitudinalMeters: 160,
            longitudinalMeters: 160
        )
        mapOptions.size = CGSize(width: size.width * 2, height: size.height * 2)
        mapOptions.preferredConfiguration = MKHybridMapConfiguration()
        let mapSnapper = MKMapSnapshotter(options: mapOptions)
        if let snap = try? await mapSnapper.start() {
            PlaceThumbnailCache.shared.store(snap.image, for: cacheKey)
            snapshotImage = snap.image
        }
    }
}

struct PlacePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LocationManager.self) private var locationManager
    @AppStorage("googlePlacesAPIKey") private var googlePlacesAPIKey: String = ""

    let mode: PlacePickerMode
    let eventCoordinate: GeoCoordinate?
    var eventName: String? = nil
    let proximityMode: DiningProximityMode
    let maxMiles: Double
    let reviews: [FoodReview]
    let onSelect: (PlaceCandidate) -> Void

    @State private var query: String = ""
    @State private var results: [PlaceCandidate] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    // View mode & interactive area map state
    @State private var presentationStyle: PickerPresentationStyle = .list
    @State private var mapCameraPosition: MapCameraPosition = .automatic
    @State private var visibleMapCenter: CLLocationCoordinate2D?
    @State private var selectedMapPlace: PlaceCandidate?
    @State private var didPanMap = false
    @State private var corridorRoute: MKRoute?

    // Randomizer & filter state
    @State private var newSpotsOnly = true
    @State private var localOnly = true
    @State private var skippedInSession: Set<String> = []
    @State private var featuredRandomPick: PlaceCandidate?
    @State private var spinCount = 0

    private let searchService = MapSearchService()
    private let cuisineChips = ["Best Local", "Tacos", "Ramen", "Italian", "Sushi", "Thai", "Burgers", "Steakhouse", "Tapas", "Dessert"]

    private var displayedResults: [PlaceCandidate] {
        guard mode == .diningRandomizer else { return results }
        return results.filter { place in
            let rev = reviewFor(place)
            if rev?.partnerSentiment == .skip || rev?.yourSentiment == .skip { return false }
            if localOnly && place.isChain { return false }
            if newSpotsOnly && (rev?.youVisited ?? false) { return false }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DateNightBackdrop(accent: mode == .amcTheaterFinder ? DateNightTheme.crimson : DateNightTheme.rose)

                VStack(spacing: 0) {
                    // Top List / Map Toggle + Category Chips
                    VStack(spacing: 8) {
                        Picker("View Mode", selection: $presentationStyle) {
                            Label("List", systemImage: "list.bullet").tag(PickerPresentationStyle.list)
                            Label("Map", systemImage: "map.fill").tag(PickerPresentationStyle.map)
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 16)

                        if mode == .eventFinder {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(EventFinderCategory.allCases) { cat in
                                        Button {
                                            query = cat.searchQuery
                                            Task { await runSearch(customCenter: presentationStyle == .map ? visibleMapCenter : nil) }
                                        } label: {
                                            Label(cat.rawValue, systemImage: cat.icon)
                                                .font(.caption.weight(.semibold))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 8)
                                                .background(.ultraThinMaterial, in: Capsule())
                                                .overlay(Capsule().strokeBorder(DateNightTheme.rose.opacity(0.28), lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }

                        if mode == .diningRandomizer {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(cuisineChips, id: \.self) { chip in
                                        Button {
                                            query = chip == "Best Local" ? "restaurant" : chip
                                            Task { await runSearch(customCenter: presentationStyle == .map ? visibleMapCenter : nil) }
                                        } label: {
                                            Text(chip)
                                                .font(.caption.weight(.semibold))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .background(.ultraThinMaterial, in: Capsule())
                                                .overlay(Capsule().strokeBorder(Color.orange.opacity(0.32), lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                    }
                    .padding(.vertical, 8)

                    if presentationStyle == .map {
                        interactiveMapView
                    } else {
                        listContentView
                    }
                }
            }
            .navigationTitle(navigationTitle)
            .searchable(text: $query, prompt: searchPrompt)
            .onSubmit(of: .search) {
                Task { await runSearch(customCenter: presentationStyle == .map ? visibleMapCenter : nil) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onChange(of: presentationStyle) { _, newStyle in
                if newStyle == .map {
                    didPanMap = false
                    fitMapToContext(animated: false)
                }
            }
            .task {
                await loadCorridorRouteIfNeeded()

                if mode == .amcTheaterFinder {
                    query = "AMC Theatre"
                    await runSearch()
                } else if mode == .diningRandomizer {
                    query = "restaurant"
                    await runSearch()
                } else if mode == .eventFinder {
                    query = ""
                    await runSearch()
                }

                fitMapToContext(animated: false)
            }
        }
    }

    // MARK: - Interactive Map View (Smart Framing for Near Event & Along the Way)

    private var interactiveMapView: some View {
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
                            fitMapToContext(animated: true)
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
                            Task { await runSearch(customCenter: visibleMapCenter) }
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

    // MARK: - List View (shows Star Ratings on BOTH Events & Restaurants!)

    private var listContentView: some View {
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

                if googlePlacesAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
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

    // MARK: - Smart Map Centering & Corridor Routing

    private func loadCorridorRouteIfNeeded() async {
        guard mode == .diningRandomizer,
              proximityMode == .alongTheWay,
              let eventGeo = eventCoordinate else { return }
        let start = locationManager.currentLocation ?? MapSearchService.defaultCoordinate
        let end = CLLocationCoordinate2D(latitude: eventGeo.latitude, longitude: eventGeo.longitude)
        let res = await searchService.drivingRoute(from: start, to: end)
        corridorRoute = res.route
    }

    /// Centers the map intelligently:
    /// - Dining (Near Event): centers on the selected Event + nearby restaurants.
    /// - Dining (Along the Way): frames the full Start -> Event corridor + en-route restaurants.
    /// - Event / AMC Finder: fits the found places (or current location if none yet).
    private func fitMapToContext(animated: Bool) {
        var coords: [CLLocationCoordinate2D] = []
        let userCoord = locationManager.currentLocation ?? MapSearchService.defaultCoordinate

        if mode == .diningRandomizer, let eventGeo = eventCoordinate {
            let eventCoord = CLLocationCoordinate2D(latitude: eventGeo.latitude, longitude: eventGeo.longitude)
            coords.append(eventCoord)
            if proximityMode == .alongTheWay {
                coords.append(userCoord)
            }
            coords.append(contentsOf: displayedResults.prefix(35).map(\.coordinate))
        } else if !displayedResults.isEmpty {
            coords.append(contentsOf: displayedResults.prefix(25).map(\.coordinate))
        } else {
            coords.append(userCoord)
        }

        let region = Self.boundingRegion(for: coords)
        if animated {
            withAnimation(.easeInOut(duration: 0.4)) {
                mapCameraPosition = .region(region)
            }
        } else {
            mapCameraPosition = .region(region)
        }
    }

    private static func boundingRegion(for coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        guard let first = coordinates.first else {
            return MKCoordinateRegion(
                center: MapSearchService.defaultCoordinate,
                latitudinalMeters: 12000,
                longitudinalMeters: 12000
            )
        }

        if coordinates.count == 1 {
            return MKCoordinateRegion(
                center: first,
                latitudinalMeters: 6500,
                longitudinalMeters: 6500
            )
        }

        var minLat = first.latitude
        var maxLat = first.latitude
        var minLon = first.longitude
        var maxLon = first.longitude

        for c in coordinates {
            minLat = min(minLat, c.latitude)
            maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude)
            maxLon = max(maxLon, c.longitude)
        }

        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2.0,
            longitude: (minLon + maxLon) / 2.0
        )
        let latDelta = max(0.03, (maxLat - minLat) * 1.45)
        let lonDelta = max(0.03, (maxLon - minLon) * 1.45)
        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
        )
    }

    private var navigationTitle: String {
        switch mode {
        case .eventFinder: return "Event Finder"
        case .diningRandomizer: return "Food Picker & Randomizer"
        case .amcTheaterFinder: return "Nearby AMC Theatres"
        }
    }

    private var searchPrompt: String {
        switch mode {
        case .eventFinder: return "Search events, bars, bowling, music..."
        case .diningRandomizer: return "Tacos, ramen, Italian, burgers..."
        case .amcTheaterFinder: return "Search AMC locations"
        }
    }

    private func reviewFor(_ place: PlaceCandidate) -> FoodReview? {
        reviews.first { $0.placeId == place.id || $0.placeName.caseInsensitiveCompare(place.name) == .orderedSame }
    }

    private func runSearch(customCenter: CLLocationCoordinate2D? = nil) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let center = customCenter ?? locationManager.currentLocation ?? MapSearchService.defaultCoordinate
        do {
            switch mode {
            case .diningRandomizer:
                let eventGeo = customCenter.map { GeoCoordinate(latitude: $0.latitude, longitude: $0.longitude) }
                    ?? eventCoordinate
                    ?? GeoCoordinate(latitude: center.latitude, longitude: center.longitude)
                results = try await searchService.searchDining(
                    query: query.isEmpty ? "restaurant" : query,
                    origin: locationManager.currentGeoCoordinate ?? GeoCoordinate(latitude: center.latitude, longitude: center.longitude),
                    event: eventGeo,
                    mode: proximityMode,
                    maxMiles: maxMiles,
                    googlePlacesAPIKey: googlePlacesAPIKey
                )
            case .eventFinder:
                let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    results = await searchService.searchMixedEvents(
                        near: center,
                        radiusMiles: 15,
                        googlePlacesAPIKey: googlePlacesAPIKey
                    )
                } else {
                    results = try await searchService.searchPlaces(
                        query: trimmed,
                        near: center,
                        radiusMiles: 15,
                        googlePlacesAPIKey: googlePlacesAPIKey
                    )
                }
            case .amcTheaterFinder:
                results = try await searchService.searchPlaces(
                    query: query.isEmpty ? "AMC" : query,
                    near: center,
                    radiusMiles: 25,
                    googlePlacesAPIKey: googlePlacesAPIKey
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func spinRandomizer() {
        let candidates = displayedResults.map { place -> RandomizerCandidate in
            let rev = reviewFor(place)
            return RandomizerCandidate(
                id: place.id,
                name: place.name,
                category: place.category,
                isChain: place.isChain,
                previouslyVisited: rev?.youVisited ?? false,
                yourSentiment: rev?.yourSentiment,
                partnerSentiment: rev?.partnerSentiment
            )
        }

        var rng = SystemRandomNumberGenerator()
        let picked = RandomizerEngine.pickRandom(
            from: candidates,
            options: RandomizerOptions(
                newSpotsOnly: newSpotsOnly,
                localOnly: localOnly,
                excludeIds: skippedInSession
            ),
            using: &rng
        )

        if let picked, let match = displayedResults.first(where: { $0.id == picked.id }) {
            featuredRandomPick = match
        } else {
            skippedInSession.removeAll()
            featuredRandomPick = displayedResults.randomElement()
        }
    }
}
