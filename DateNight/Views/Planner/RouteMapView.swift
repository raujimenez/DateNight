import SwiftUI
import MapKit
import UIKit
import DateNightCore

enum StopFocus: String, CaseIterable, Identifiable {
    case dinner = "Dinner Pin"
    case event = "Event Pin"

    var id: String { rawValue }
}

enum MapVisualStyle: String, CaseIterable, Identifiable {
    case satellite = "Satellite"
    case standard = "Map"

    var id: String { rawValue }
}

/// Identifiable wrapper so we can present `MKLookAroundViewController` reliably in `.fullScreenCover`.
private struct PresentedLookAround: Identifiable {
    let id = UUID()
    let scene: MKLookAroundScene
}

/// Native UIKit wrapper for `MKLookAroundViewController` (avoids SwiftUI `.lookAroundViewer`
/// silent-failure quirks when presented from inside a sheet).
private struct LookAroundSheetController: UIViewControllerRepresentable {
    let scene: MKLookAroundScene
    let onDismiss: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onDismiss: onDismiss)
    }

    func makeUIViewController(context: Context) -> MKLookAroundViewController {
        let vc = MKLookAroundViewController(scene: scene)
        vc.delegate = context.coordinator
        vc.isNavigationEnabled = true
        vc.showsRoadLabels = true
        return vc
    }

    func updateUIViewController(_ uiViewController: MKLookAroundViewController, context: Context) {}

    final class Coordinator: NSObject, MKLookAroundViewControllerDelegate {
        let onDismiss: () -> Void
        init(onDismiss: @escaping () -> Void) { self.onDismiss = onDismiss }

        func lookAroundViewControllerDidDismissFullScreen(_ viewController: MKLookAroundViewController) {
            onDismiss()
        }
    }
}

struct RouteMapView: View {
    @Environment(\.dismiss) private var dismiss

    let origin: CLLocationCoordinate2D
    let dinner: PlaceCandidate?
    let event: PlaceCandidate?
    let order: DateOrder
    let leg1Route: MKRoute?
    let leg2Route: MKRoute?
    var onUpdateDinnerPin: ((CLLocationCoordinate2D) -> Void)?
    var onUpdateEventPin: ((CLLocationCoordinate2D) -> Void)?

    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var focusedStop: StopFocus = .dinner
    @State private var mapStyleChoice: MapVisualStyle = .satellite
    @State private var isMovingPin = false

    @State private var presentedLookAround: PresentedLookAround?
    @State private var isLoadingLookAround = false
    @State private var statusNote: String?

    private var activePlace: PlaceCandidate? {
        switch focusedStop {
        case .dinner: return dinner ?? event
        case .event: return event ?? dinner
        }
    }

    private var orderedStops: (first: PlaceCandidate?, second: PlaceCandidate?) {
        switch order {
        case .dinnerThenEvent: return (dinner, event)
        case .eventThenDinner: return (event, dinner)
        }
    }

    private var roadSnappedRouteEndpoint: CLLocationCoordinate2D? {
        let route: MKRoute?
        switch (focusedStop, order) {
        case (.dinner, .dinnerThenEvent), (.event, .eventThenDinner):
            route = leg1Route
        case (.event, .dinnerThenEvent), (.dinner, .eventThenDinner):
            route = leg2Route ?? leg1Route
        }
        guard let polyline = route?.polyline, polyline.pointCount > 0 else { return nil }
        return polyline.points()[polyline.pointCount - 1].coordinate
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Top controls
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Picker("Inspect Stop", selection: $focusedStop) {
                            if dinner != nil {
                                Text("Dinner").tag(StopFocus.dinner)
                            }
                            if event != nil {
                                Text("Event").tag(StopFocus.event)
                            }
                        }
                        .pickerStyle(.segmented)

                        Picker("Map Style", selection: $mapStyleChoice) {
                            ForEach(MapVisualStyle.allCases) { style in
                                Text(style.rawValue).tag(style)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 165)
                    }

                    HStack {
                        Toggle(isOn: $isMovingPin) {
                            Label(
                                isMovingPin ? "Tap map to place pin" : "Move Parking Pin",
                                systemImage: isMovingPin ? "mappin.and.ellipse" : "hand.tap"
                            )
                            .font(.caption.weight(.semibold))
                        }
                        .toggleStyle(.button)
                        .tint(isMovingPin ? DateNightTheme.rose : .secondary)

                        Spacer()

                        if let place = activePlace {
                            Button {
                                zoomToPlace(place)
                            } label: {
                                Label("Zoom Parking", systemImage: "plus.magnifyingglass")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.bar)

                // Responsive Satellite / Standard Map
                MapReader { proxy in
                    Map(position: $cameraPosition) {
                        Annotation("Start", coordinate: origin) {
                            pinBadge(icon: "house.fill", color: .blue, label: "Start")
                        }

                        if let dinner {
                            let stepNum = order == .dinnerThenEvent ? "1" : "2"
                            let tag = dinner.isCustomParkingPin ? "\(stepNum) (P)" : stepNum
                            Annotation("\(stepNum). \(dinner.name)", coordinate: dinner.coordinate) {
                                pinBadge(
                                    icon: dinner.isCustomParkingPin ? "parkingsign.circle.fill" : "fork.knife",
                                    color: .orange,
                                    label: tag
                                )
                            }
                        }

                        if let event {
                            let stepNum = order == .dinnerThenEvent ? "2" : "1"
                            let tag = event.isCustomParkingPin ? "\(stepNum) (P)" : stepNum
                            Annotation("\(stepNum). \(event.name)", coordinate: event.coordinate) {
                                pinBadge(
                                    icon: event.isCustomParkingPin ? "parkingsign.circle.fill" : "sparkles",
                                    color: .purple,
                                    label: tag
                                )
                            }
                        }

                        if let leg1Route {
                            MapPolyline(leg1Route.polyline)
                                .stroke(DateNightTheme.rose, lineWidth: 5)
                        }

                        if let leg2Route {
                            MapPolyline(leg2Route.polyline)
                                .stroke(DateNightTheme.indigo, lineWidth: 5)
                        }
                    }
                    .mapStyle(
                        mapStyleChoice == .satellite
                            ? .hybrid(elevation: .flat)
                            : .standard(elevation: .flat)
                    )
                    .overlay {
                        if isMovingPin {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture { screenPoint in
                                    guard let newCoord = proxy.convert(screenPoint, from: .local) else { return }
                                    switch focusedStop {
                                    case .dinner where dinner != nil:
                                        onUpdateDinnerPin?(newCoord)
                                    case .event where event != nil:
                                        onUpdateEventPin?(newCoord)
                                    default:
                                        if dinner != nil {
                                            onUpdateDinnerPin?(newCoord)
                                        } else if event != nil {
                                            onUpdateEventPin?(newCoord)
                                        }
                                    }
                                    isMovingPin = false
                                    statusNote = "Parking pin updated! Both Apple & Google Maps routes now target this spot."
                                }
                        }
                    }
                    .mapControls {
                        MapCompass()
                        MapScaleView()
                    }
                }

                // Bottom Parking Scout & Multi-Stop Navigation Bar
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(activePlace?.name ?? "Stop")
                            .font(.subheadline.bold())
                        Text(statusNote ?? "Tap Street View to scout parking, or open both stops in Apple or Google Maps.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 8) {
                        Button {
                            if let coord = activePlace?.coordinate {
                                Task { await launchStreetView(for: coord) }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                if isLoadingLookAround {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "binoculars.fill")
                                }
                                Text(isLoadingLookAround ? "Opening..." : "Street View")
                                    .font(.caption.weight(.bold))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DateNightTheme.rose)
                        .disabled(isLoadingLookAround || activePlace == nil)

                        Button {
                            PlaceCandidate.openMultiStopInAppleMaps(first: orderedStops.first, second: orderedStops.second)
                        } label: {
                            Label("Apple Maps", systemImage: "car.fill")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            PlaceCandidate.openMultiStopInGoogleMaps(first: orderedStops.first, second: orderedStops.second)
                        } label: {
                            Label("Google Maps", systemImage: "map.fill")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding()
                .background(.ultraThinMaterial)
            }
            .navigationTitle("Route & Parking Scout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fullScreenCover(item: $presentedLookAround) { item in
                ZStack(alignment: .topTrailing) {
                    LookAroundSheetController(scene: item.scene) {
                        presentedLookAround = nil
                    }
                    .ignoresSafeArea()

                    Button {
                        presentedLookAround = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .black.opacity(0.6))
                    }
                    .padding(.top, 54)
                    .padding(.trailing, 18)
                }
            }
            .onAppear {
                if dinner == nil && event != nil {
                    focusedStop = .event
                }
                if let place = activePlace {
                    cameraPosition = .region(
                        MKCoordinateRegion(
                            center: place.coordinate,
                            latitudinalMeters: 900,
                            longitudinalMeters: 900
                        )
                    )
                }
            }
            .onChange(of: focusedStop) { _, _ in
                statusNote = nil
                if let place = activePlace {
                    zoomToPlace(place)
                }
            }
        }
    }

    private func zoomToPlace(_ place: PlaceCandidate) {
        withAnimation(.easeInOut(duration: 0.35)) {
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: place.coordinate,
                    latitudinalMeters: 350,
                    longitudinalMeters: 350
                )
            )
        }
    }

    /// Tries native Apple Look Around first (road-snapped), and if Apple doesn't cover that
    /// suburb/lot, automatically opens Google Street View at the road-snapped coordinate so
    /// the Street View button ALWAYS shows street-level imagery.
    private func launchStreetView(for coordinate: CLLocationCoordinate2D) async {
        isLoadingLookAround = true
        statusNote = nil
        defer { isLoadingLookAround = false }

        let targetRoad = roadSnappedRouteEndpoint ?? coordinate
        var candidates: [CLLocationCoordinate2D] = [coordinate]
        if let snapped = roadSnappedRouteEndpoint {
            candidates.append(snapped)
        }
        let d: Double = 0.00045
        candidates.append(CLLocationCoordinate2D(latitude: coordinate.latitude + d, longitude: coordinate.longitude))
        candidates.append(CLLocationCoordinate2D(latitude: coordinate.latitude - d, longitude: coordinate.longitude))
        candidates.append(CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude + d))
        candidates.append(CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude - d))

        for point in candidates {
            if Task.isCancelled { return }
            let request = MKLookAroundSceneRequest(coordinate: point)
            if let scene = try? await request.scene {
                presentedLookAround = PresentedLookAround(scene: scene)
                return
            }
        }

        // Apple Look Around doesn't cover this area — seamlessly open Google Street View instead!
        statusNote = "Opening Google Street View for this area..."
        let gsvURL = URL(string: "https://www.google.com/maps/@?api=1&map_action=pano&viewpoint=\(targetRoad.latitude),\(targetRoad.longitude)")
        if let gsvURL {
            _ = await UIApplication.shared.open(gsvURL)
        }
    }

    private func pinBadge(icon: String, color: Color, label: String) -> some View {
        VStack(spacing: 2) {
            ZStack {
                Circle()
                    .fill(color)
                    .frame(width: 34, height: 34)
                Image(systemName: icon)
                    .foregroundStyle(.white)
                    .font(.system(size: 15, weight: .bold))
            }
            Text(label)
                .font(.caption2.bold())
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.ultraThinMaterial, in: Capsule())
        }
    }
}
