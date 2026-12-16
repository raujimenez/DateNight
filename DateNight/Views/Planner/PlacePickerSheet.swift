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

struct PlacePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LocationManager.self) private var locationManager
    @Environment(APIKeySettings.self) private var apiKeys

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
            if newSpotsOnly && rev != nil { return false }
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

                        LocationFallbackBanner()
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
                        PickerMapView(
                            mode: mode,
                            eventCoordinate: eventCoordinate,
                            eventName: eventName,
                            proximityMode: proximityMode,
                            isLoading: isLoading,
                            corridorRoute: corridorRoute,
                            displayedResults: displayedResults,
                            mapCameraPosition: $mapCameraPosition,
                            visibleMapCenter: $visibleMapCenter,
                            selectedMapPlace: $selectedMapPlace,
                            didPanMap: $didPanMap,
                            reviewFor: reviewFor,
                            runSearch: { await runSearch(customCenter: $0) },
                            fitMap: { fitMapToContext(animated: $0) },
                            onSelect: onSelect
                        )
                    } else {
                        PickerListView(
                            mode: mode,
                            proximityMode: proximityMode,
                            isLoading: isLoading,
                            errorMessage: errorMessage,
                            displayedResults: displayedResults,
                            presentationStyle: $presentationStyle,
                            mapCameraPosition: $mapCameraPosition,
                            selectedMapPlace: $selectedMapPlace,
                            newSpotsOnly: $newSpotsOnly,
                            localOnly: $localOnly,
                            skippedInSession: $skippedInSession,
                            featuredRandomPick: $featuredRandomPick,
                            spinCount: $spinCount,
                            reviewFor: reviewFor,
                            spinRandomizer: spinRandomizer,
                            onSelect: onSelect
                        )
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

    // MARK: - Smart Map Centering & Corridor Routing

    private func loadCorridorRouteIfNeeded() async {
        guard mode == .diningRandomizer,
              proximityMode == .alongTheWay,
              let eventGeo = eventCoordinate else { return }
        let start = locationManager.effectiveOrigin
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
        let userCoord = locationManager.effectiveOrigin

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

        let center = customCenter ?? locationManager.effectiveOrigin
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
                    googlePlacesAPIKey: apiKeys.googlePlacesAPIKey
                )
            case .eventFinder:
                let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    results = await searchService.searchMixedEvents(
                        near: center,
                        radiusMiles: 15,
                        googlePlacesAPIKey: apiKeys.googlePlacesAPIKey
                    )
                } else {
                    results = try await searchService.searchPlaces(
                        query: trimmed,
                        near: center,
                        radiusMiles: 15,
                        googlePlacesAPIKey: apiKeys.googlePlacesAPIKey
                    )
                }
            case .amcTheaterFinder:
                results = try await searchService.searchPlaces(
                    query: query.isEmpty ? "AMC" : query,
                    near: center,
                    radiusMiles: 25,
                    googlePlacesAPIKey: apiKeys.googlePlacesAPIKey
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
                previouslyVisited: rev != nil,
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
