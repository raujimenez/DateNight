import SwiftUI
import SwiftData
import MapKit
import SafariServices
import UIKit
import DateNightCore

enum MovieStep: Int, CaseIterable, Identifiable {
    case movie = 0
    case food = 1
    case schedule = 2

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .movie: return "Movie"
        case .food: return "Food"
        case .schedule: return "Timeline"
        }
    }

    var headline: String {
        switch self {
        case .movie: return "Pick a theater & showtime"
        case .food: return "Grab a quick local bite?"
        case .schedule: return "Movie night is locked in."
        }
    }
}

private struct InAppSafariSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

struct AMCMovieDateView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(LocationManager.self) private var locationManager
    @Query private var favoriteTheaters: [FavoriteTheater]
    @Query private var reviews: [FoodReview]
    @Environment(APIKeySettings.self) private var apiKeys

    @State private var vm = ItineraryViewModel(
        nightMode: .amcMovie,
        anchorTime: Calendar.current.date(bySettingHour: 19, minute: 15, second: 0, of: Date()) ?? Date(),
        dinnerDuration: 50,
        eventDuration: 135,
        bufferMinutes: 15,
        driveBetweenMinutes: 8,
        defaultDinnerName: "Quick Local Bite"
    )

    @State private var currentStep: MovieStep = .movie
    @State private var proximityMode: DiningProximityMode = .alongTheWay


    // Live vm.anchorTime list state
    @State private var showShowtimeKeySetup = false
    @State private var liveBrowserURL: URL?

    @State private var showTheaterPicker = false
    @State private var showFoodPicker = false
    @State private var showMapSheet = false

    private let searchService = MapSearchService()
    private let quickShowtimeSlots = ["4:30 PM", "5:15 PM", "6:00 PM", "6:45 PM", "7:15 PM", "7:45 PM", "8:30 PM", "9:15 PM"]

    var body: some View {
        NavigationStack {
            ZStack {
                DateNightBackdrop(accent: DateNightTheme.crimson)

                VStack(spacing: 0) {
                    // Slim 3-Step Bar
                    HStack(spacing: 8) {
                        ForEach(MovieStep.allCases) { step in
                            let isActive = step == currentStep
                            let isDone = step.rawValue < currentStep.rawValue
                            Button {
                                withAnimation(.snappy) { currentStep = step }
                            } label: {
                                VStack(spacing: 5) {
                                    Capsule()
                                        .fill(isActive || isDone ? DateNightTheme.crimson : Color.secondary.opacity(0.22))
                                        .frame(height: 4)
                                    Text(step.label)
                                        .font(.caption2.weight(isActive ? .bold : .medium))
                                        .foregroundStyle(isActive ? DateNightTheme.crimson : .secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 10)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            LocationFallbackBanner()

                            Text(currentStep.headline)
                                .font(.title2.bold())
                                .padding(.horizontal, 4)

                            switch currentStep {
                            case .movie:
                                MovieTheaterStepView(
                                    vm: vm,
                                    showShowtimeKeySetup: $showShowtimeKeySetup,
                                    favoriteTheaters: favoriteTheaters,
                                    quickShowtimeSlots: quickShowtimeSlots,
                                    onPickTheater: { showTheaterPicker = true },
                                    onFavoriteSelected: {
                                        Task {
                                            await updateDriveTimes()
                                            await loadLiveShowtimes()
                                        }
                                    },
                                    onOpenLiveList: { openLiveShowtimesBrowser(for: $0) },
                                    onSelectShowtime: { selectLiveShowtime(movie: $0, timeString: $1) },
                                    onLoadShowtimes: { Task { await loadLiveShowtimes() } }
                                )
                            case .food:
                                MovieFoodStepView(vm: vm, proximityMode: $proximityMode) { showFoodPicker = true }
                            case .schedule:
                                MovieScheduleStepView(vm: vm)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                        .padding(.bottom, 24)
                    }

                    // Bottom Guided Navigation
                    HStack(spacing: 12) {
                        if currentStep != .movie {
                            Button {
                                withAnimation(.snappy) {
                                    currentStep = MovieStep(rawValue: currentStep.rawValue - 1) ?? .movie
                                }
                            } label: {
                                Label("Back", systemImage: "chevron.left")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 14)
                                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }

                        if currentStep != .schedule {
                            Button {
                                withAnimation(.snappy) {
                                    currentStep = MovieStep(rawValue: currentStep.rawValue + 1) ?? .schedule
                                }
                            } label: {
                                HStack {
                                    Text(currentStep == .movie ? "Next: Quick Bite" : "See Movie Timeline")
                                        .font(.headline)
                                    Image(systemName: "arrow.right")
                                        .font(.subheadline.bold())
                                }
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(DateNightTheme.cinemaGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                        } else {
                            Button { showMapSheet = true } label: {
                                Label("Scout Parking & Street View", systemImage: "binoculars.fill")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(DateNightTheme.cinemaGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .disabled(vm.selectedDinner == nil && vm.selectedEvent == nil)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial)
                }
            }
            .navigationTitle("AMC A-List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        AMCLauncher.open()
                    } label: {
                        Label("AMC", systemImage: "ticket.fill")
                            .font(.caption.bold())
                    }
                }
            }
            .onChange(of: vm.order) { _, _ in
                Task { await updateDriveTimes() }
            }
            .sheet(isPresented: $showTheaterPicker) {
                PlacePickerSheet(
                    mode: .amcTheaterFinder,
                    eventCoordinate: nil,
                    proximityMode: .nearEvent,
                    maxMiles: 20,
                    reviews: reviews
                ) { picked in
                    vm.selectedEvent = picked
                    Task {
                        await updateDriveTimes()
                        await loadLiveShowtimes()
                    }
                }
            }
            .sheet(isPresented: $showFoodPicker) {
                PlacePickerSheet(
                    mode: .diningRandomizer,
                    eventCoordinate: vm.selectedEvent?.geoCoordinate,
                    eventName: vm.selectedEvent?.name,
                    proximityMode: proximityMode,
                    maxMiles: 3.5,
                    reviews: reviews
                ) { picked in
                    vm.selectedDinner = picked
                    Task { await updateDriveTimes() }
                }
            }
            .sheet(isPresented: $showMapSheet) {
                RouteMapView(
                    origin: locationManager.effectiveOrigin,
                    dinner: vm.selectedDinner,
                    event: vm.selectedEvent,
                    order: vm.order,
                    leg1Route: vm.leg1Route,
                    leg2Route: vm.leg2Route,
                    onUpdateDinnerPin: { newCoord in
                        if let current = vm.selectedDinner {
                            vm.selectedDinner = current.withCustomParkingPin(newCoord)
                            Task { await updateDriveTimes() }
                        }
                    },
                    onUpdateEventPin: { newCoord in
                        if let current = vm.selectedEvent {
                            vm.selectedEvent = current.withCustomParkingPin(newCoord)
                            Task { await updateDriveTimes() }
                        }
                    }
                )
            }
            .sheet(isPresented: Binding(
                get: { liveBrowserURL != nil },
                set: { if !$0 { liveBrowserURL = nil } }
            )) {
                if let url = liveBrowserURL {
                    InAppSafariSheet(url: url)
                        .ignoresSafeArea()
                }
            }
        }
    }

    private func selectLiveShowtime(movie: String, timeString: String) {
        withAnimation(.snappy) {
            vm.movieTitle = movie
            vm.showtimeLabel = timeString
            if let parsed = AMCShowtimeService.parseShowtime(timeString, on: vm.anchorTime) {
                vm.anchorTime = parsed
            }
        }
    }

    private func loadLiveShowtimes() async {
        await vm.loadLiveShowtimes(serpAPIKey: apiKeys.serpAPIKey)
    }

    private func openLiveShowtimesBrowser(for theater: PlaceCandidate) {
        let q = "\(theater.name) showtimes today".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "AMC+showtimes"
        liveBrowserURL = URL(string: "https://www.google.com/search?q=\(q)")
    }

    private func updateDriveTimes() async {
        await vm.recalculateRoutes(from: locationManager.effectiveOrigin)
    }
}
