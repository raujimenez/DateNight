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
        case .movie: return "Pick a theater & vm.anchorTime"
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
    @State private var selectedDate: Date = Date()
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
                                stepMovie
                            case .food:
                                stepFood
                            case .schedule:
                                stepSchedule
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

    private var stepMovie: some View {
        VStack(spacing: 14) {
            // Quick shortcuts for AMC App & Apple Wallet
            HStack(spacing: 10) {
                Button { AMCLauncher.open() } label: {
                    GlassCard {
                        HStack(spacing: 8) {
                            Image(systemName: "ticket.fill").foregroundStyle(DateNightTheme.crimson)
                            Text("AMC App").font(.subheadline.bold()).foregroundStyle(.primary)
                            Spacer()
                        }
                    }
                }
                .buttonStyle(.plain)

                if let walletURL = URL(string: "shoebox://") {
                    Link(destination: walletURL) {
                        GlassCard {
                            HStack(spacing: 8) {
                                Image(systemName: "wallet.pass.fill").foregroundStyle(.primary)
                                Text("Wallet").font(.subheadline.bold()).foregroundStyle(.primary)
                                Spacer()
                            }
                        }
                    }
                }
            }

            // Theater Picker Card
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    if !favoriteTheaters.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(favoriteTheaters) { fav in
                                    Button {
                                        vm.selectedEvent = PlaceCandidate(
                                            id: fav.id.uuidString,
                                            name: fav.name,
                                            category: "AMC",
                                            address: fav.address,
                                            latitude: fav.latitude,
                                            longitude: fav.longitude,
                                            phoneNumber: nil,
                                            url: nil,
                                            distanceMiles: nil,
                                            detourMiles: nil,
                                            isChain: false
                                        )
                                        Task {
                                            await updateDriveTimes()
                                            await loadLiveShowtimes()
                                        }
                                    } label: {
                                        Label(fav.name, systemImage: "star.fill")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(DateNightTheme.crimson.opacity(0.14), in: Capsule())
                                            .foregroundStyle(DateNightTheme.crimson)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    Button { showTheaterPicker = true } label: {
                        HStack(spacing: 12) {
                            IconMedallion(systemName: "film.fill", colors: [DateNightTheme.crimson, .orange])
                            VStack(alignment: .leading, spacing: 2) {
                                Text(vm.selectedEvent?.name ?? "Select Your AMC Theater")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(vm.selectedEvent?.address ?? "Tap to pick a nearby AMC location")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)

                    if let theater = vm.selectedEvent,
                       !favoriteTheaters.contains(where: { $0.name == theater.name }) {
                        Button {
                            modelContext.insert(
                                FavoriteTheater(
                                    name: theater.name,
                                    address: theater.address,
                                    latitude: theater.latitude,
                                    longitude: theater.longitude
                                )
                            )
                        } label: {
                            Label("Save Favorite AMC", systemImage: "star")
                                .font(.caption.bold())
                        }
                        .buttonStyle(.bordered)
                        .tint(DateNightTheme.crimson)
                    }
                }
            }

            // Live Showtimes List (Selectable Showtime Pills — Zero Typing!)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionTitle(
                        title: "Showtimes",
                        subtitle: vm.selectedEvent == nil ? "Pick AMC above" : (vm.liveShowings.isEmpty ? "Tap a time or browse live" : "\(vm.liveShowings.count) movies today")
                    )
                    if let theater = vm.selectedEvent {
                        Button {
                            openLiveShowtimesBrowser(for: theater)
                        } label: {
                            Label("Live List", systemImage: "safari.fill")
                                .font(.caption.bold())
                                .foregroundStyle(DateNightTheme.crimson)
                        }
                    }
                }

                if vm.isLoadingShowtimes {
                    GlassCard {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Loading today's AMC showtimes...")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else if !vm.liveShowings.isEmpty {
                    ForEach(vm.liveShowings) { showing in
                        GlassCard {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(showing.title)
                                        .font(.headline.bold())
                                    Spacer()
                                    if let format = showing.format {
                                        Text(format)
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(DateNightTheme.crimson.opacity(0.15), in: Capsule())
                                            .foregroundStyle(DateNightTheme.crimson)
                                    }
                                }

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(showing.times, id: \.self) { timeStr in
                                            let isPicked = vm.movieTitle == showing.title && vm.showtimeLabel == timeStr
                                            Button {
                                                selectLiveShowtime(movie: showing.title, timeString: timeStr)
                                            } label: {
                                                Text(timeStr)
                                                    .font(.caption.bold().monospacedDigit())
                                                    .padding(.horizontal, 12)
                                                    .padding(.vertical, 8)
                                                    .background(isPicked ? DateNightTheme.crimson : Color.secondary.opacity(0.14), in: Capsule())
                                                    .foregroundStyle(isPicked ? .white : .primary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }
                } else {
                    // Clean zero-typing vm.anchorTime selector + one-tap in-app live vm.anchorTime sheet
                    GlassCard {
                        VStack(alignment: .leading, spacing: 12) {
                            if let theater = vm.selectedEvent {
                                Button {
                                    openLiveShowtimesBrowser(for: theater)
                                } label: {
                                    HStack {
                                        Image(systemName: "film.stack.fill")
                                        Text("Browse Today's Live Showtimes at \(theater.name)")
                                            .font(.subheadline.bold())
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: "arrow.up.right")
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)
                                    .background(DateNightTheme.cinemaGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }

                            Text("Tap your showtime:")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 8)], spacing: 8) {
                                ForEach(quickShowtimeSlots, id: \.self) { slot in
                                    let isSelected = vm.showtimeLabel == slot
                                    Button {
                                        selectLiveShowtime(movie: vm.selectedEvent?.name ?? "AMC Movie", timeString: slot)
                                    } label: {
                                        Text(slot)
                                            .font(.caption.bold().monospacedDigit())
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 8)
                                            .background(isSelected ? DateNightTheme.crimson : Color.secondary.opacity(0.12), in: Capsule())
                                            .foregroundStyle(isSelected ? .white : .primary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            DatePicker("Or pick exact time", selection: $vm.anchorTime, displayedComponents: [.date, .hourAndMinute])
                                .font(.caption.weight(.semibold))

                            if apiKeys.serpAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Divider()
                                DisclosureGroup("Load Live Showtimes Natively (Free Key)", isExpanded: $showShowtimeKeySetup) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text("Paste a free SerpApi key once and every AMC you pick will load today's movies & tappable showtimes right here inside the app:")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)

                                        APIKeyField(title: "Paste SerpApi key", keyPath: \.serpAPIKey, apiKeys: apiKeys)
                                            .textFieldStyle(.roundedBorder)
                                            .textInputAutocapitalization(.never)
                                            .autocorrectionDisabled()

                                        HStack {
                                            if let signupURL = URL(string: "https://serpapi.com/users/sign_up") {
                                                Link("Get Free Key", destination: signupURL)
                                                    .font(.caption.bold())
                                            }
                                            Spacer()
                                            Button("Load Now") {
                                                showShowtimeKeySetup = false
                                                Task { await loadLiveShowtimes() }
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .tint(DateNightTheme.crimson)
                                            .controlSize(.small)
                                            .disabled(apiKeys.serpAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                        }
                                    }
                                    .padding(.top, 6)
                                }
                                .font(.caption.weight(.semibold))
                                .tint(DateNightTheme.crimson)
                            }
                        }
                    }
                }
            }
        }
    }

    private var stepFood: some View {
        VStack(spacing: 14) {
            GlassCard {
                VStack(spacing: 12) {
                    Picker("Eat", selection: $vm.order) {
                        Text("Before Movie").tag(DateOrder.dinnerThenEvent)
                        Text("After Movie").tag(DateOrder.eventThenDinner)
                    }
                    .pickerStyle(.segmented)

                    Picker("Search Area", selection: $proximityMode) {
                        ForEach(DiningProximityMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Stepper("Meal Time: \(vm.dinnerDuration) min", value: $vm.dinnerDuration, in: 30...120, step: 10)
                        .font(.subheadline)
                }
            }

            Button { showFoodPicker = true } label: {
                GlassCard {
                    HStack(spacing: 14) {
                        IconMedallion(systemName: "dice.fill", colors: [.orange, DateNightTheme.rose], size: 46)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(vm.selectedDinner?.name ?? "Pick or Spin a Quick Local Bite")
                                .font(.headline.bold())
                                .foregroundStyle(.primary)
                            if let food = vm.selectedDinner {
                                Text("\(food.estimatedCostForTwo) • \(food.address)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            } else {
                                Text("Local spots \(proximityMode.rawValue.lowercased()) with cost estimates")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var stepSchedule: some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("AMC A-LIST", systemImage: "ticket.fill")
                        .font(.caption2.weight(.heavy))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.white.opacity(0.20), in: Capsule())
                    Spacer()
                    Text("Showtime \(vm.anchorTime.formatted(date: .omitted, time: .shortened))")
                        .font(.caption.bold())
                }
                Text(vm.movieTitle.isEmpty ? "Leave Home By" : vm.movieTitle)
                    .font(.subheadline.weight(.medium))
                    .opacity(0.9)
                Text(vm.timeline.leaveHomeAt.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("Includes 15m buffer for parking, A-List QR scan & concessions.")
                    .font(.caption)
                    .opacity(0.85)
            }
            .foregroundStyle(.white)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DateNightTheme.cinemaGradient, in: RoundedRectangle(cornerRadius: 24, style: .continuous))

            GlassCard {
                VStack(alignment: .leading, spacing: 0) {
                    if let warning = vm.timeline.warning {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.bottom, 10)
                    }

                    ForEach(Array(vm.timeline.steps.enumerated()), id: \.element.id) { index, step in
                        HStack(alignment: .top, spacing: 14) {
                            VStack(spacing: 0) {
                                Circle()
                                    .fill(step.kind == .event ? DateNightTheme.crimson : .orange)
                                    .frame(width: 11, height: 11)
                                    .padding(.top, 4)
                                if index < vm.timeline.steps.count - 1 {
                                    Rectangle()
                                        .fill(Color.secondary.opacity(0.25))
                                        .frame(width: 2)
                                        .frame(minHeight: 28)
                                }
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(step.startTime.formatted(date: .omitted, time: .shortened))
                                    .font(.caption.bold().monospacedDigit())
                                    .foregroundStyle(DateNightTheme.crimson)
                                Text(step.title)
                                    .font(.subheadline.weight(.semibold))
                                Text(step.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.bottom, index < vm.timeline.steps.count - 1 ? 12 : 0)
                            Spacer()
                        }
                    }
                }
            }

            if vm.selectedDinner != nil || vm.selectedEvent != nil {
                HStack(spacing: 10) {
                    Button {
                        let first = vm.order == .dinnerThenEvent ? vm.selectedDinner : vm.selectedEvent
                        let second = vm.order == .dinnerThenEvent ? vm.selectedEvent : vm.selectedDinner
                        PlaceCandidate.openMultiStopInAppleMaps(first: first, second: second)
                    } label: {
                        GlassCard {
                            HStack {
                                Image(systemName: "car.fill").foregroundStyle(.blue)
                                Text("Apple Maps (2 Stops)")
                                    .font(.caption.bold())
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    Button {
                        let first = vm.order == .dinnerThenEvent ? vm.selectedDinner : vm.selectedEvent
                        let second = vm.order == .dinnerThenEvent ? vm.selectedEvent : vm.selectedDinner
                        PlaceCandidate.openMultiStopInGoogleMaps(first: first, second: second)
                    } label: {
                        GlassCard {
                            HStack {
                                Image(systemName: "map.fill").foregroundStyle(.green)
                                Text("Google Maps (2 Stops)")
                                    .font(.caption.bold())
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func selectLiveShowtime(movie: String, timeString: String) {
        withAnimation(.snappy) {
            vm.movieTitle = movie
            vm.showtimeLabel = timeString
            if let parsed = AMCShowtimeService.parseShowtime(timeString, on: selectedDate) {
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
