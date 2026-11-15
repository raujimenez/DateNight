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

struct MovieShowing: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let format: String?
    let times: [String]
}

/// Fetches live theater showtimes via SerpApi (Google Showtimes) when a free API key is configured.
@MainActor
final class AMCShowtimeService {
    func fetchShowtimes(theaterName: String, address: String, serpAPIKey: String) async -> [MovieShowing] {
        let key = serpAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return [] }

        let query = "\(theaterName) showtimes"
        var comps = URLComponents(string: "https://serpapi.com/search.json")
        comps?.queryItems = [
            URLQueryItem(name: "engine", value: "google"),
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "location", value: address.isEmpty ? "Dallas, Texas" : address),
            URLQueryItem(name: "api_key", value: key)
        ]
        guard let url = comps?.url else { return [] }

        guard let (data, response) = try? await URLSession.shared.data(from: url),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let showtimesArray = json["showtimes"] as? [[String: Any]] else {
            return []
        }

        // Pull today's movies from the first day entry
        guard let firstDay = showtimesArray.first,
              let movies = firstDay["movies"] as? [[String: Any]] else {
            return []
        }

        return movies.compactMap { movie in
            guard let name = movie["name"] as? String else { return nil }
            let showingGroups = movie["showing"] as? [[String: Any]] ?? []
            var allTimes: [String] = []
            var detectedFormat: String?
            for group in showingGroups {
                if detectedFormat == nil, let type = group["type"] as? String, !type.isEmpty {
                    detectedFormat = type
                }
                if let times = group["time"] as? [String] {
                    allTimes.append(contentsOf: times)
                }
            }
            guard !allTimes.isEmpty else { return nil }
            return MovieShowing(
                id: "\(name)-\(allTimes.joined(separator: ","))",
                title: name,
                format: detectedFormat,
                times: allTimes
            )
        }
    }

    /// Parses a showtime string like "7:15pm" or "19:30" into a `Date` on the selected day.
    static func parseShowtime(_ raw: String, on day: Date) -> Date? {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .uppercased()

        let formats = ["h:mma", "hh:mma", "H:mm", "ha"]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")

        for fmt in formats {
            formatter.dateFormat = fmt
            if let parsed = formatter.date(from: cleaned) {
                let cal = Calendar.current
                let timeParts = cal.dateComponents([.hour, .minute], from: parsed)
                return cal.date(
                    bySettingHour: timeParts.hour ?? 19,
                    minute: timeParts.minute ?? 0,
                    second: 0,
                    of: day
                )
            }
        }
        return nil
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
    @AppStorage("serpAPIKey") private var serpAPIKey: String = ""

    @State private var currentStep: MovieStep = .movie
    @State private var selectedDate: Date = Date()
    @State private var movieTitle: String = ""
    @State private var selectedShowtimeLabel: String = ""
    @State private var showtime: Date = Calendar.current.date(bySettingHour: 19, minute: 15, second: 0, of: Date()) ?? Date()
    @State private var movieRuntimeMinutes: Int = 135
    @State private var order: DateOrder = .dinnerThenEvent
    @State private var quickMealMinutes: Int = 50
    @State private var proximityMode: DiningProximityMode = .alongTheWay

    @State private var selectedTheater: PlaceCandidate?
    @State private var selectedFood: PlaceCandidate?
    @State private var driveToFirstMinutes: Int = 15
    @State private var driveBetweenMinutes: Int = 8
    @State private var leg1Route: MKRoute?
    @State private var leg2Route: MKRoute?

    // Live showtime list state
    @State private var liveShowings: [MovieShowing] = []
    @State private var isLoadingShowtimes = false
    @State private var showShowtimeKeySetup = false
    @State private var liveBrowserURL: URL?

    @State private var showTheaterPicker = false
    @State private var showFoodPicker = false
    @State private var showMapSheet = false

    private let searchService = MapSearchService()
    private let showtimeService = AMCShowtimeService()
    private let quickShowtimeSlots = ["4:30 PM", "5:15 PM", "6:00 PM", "6:45 PM", "7:15 PM", "7:45 PM", "8:30 PM", "9:15 PM"]

    private var timeline: ComputedTimeline {
        TimelineEngine.compute(
            TimelineInput(
                order: order,
                anchor: .eventStart,
                anchorTime: showtime,
                dinnerDurationMinutes: quickMealMinutes,
                eventDurationMinutes: movieRuntimeMinutes,
                bufferMinutes: 15,
                driveToFirstStopMinutes: driveToFirstMinutes,
                driveBetweenStopsMinutes: driveBetweenMinutes,
                dinnerName: selectedFood?.name ?? "Quick Local Bite",
                eventName: movieTitle.isEmpty ? (selectedTheater?.name ?? "AMC Movie") : "\(movieTitle) @ \(selectedTheater?.name ?? "AMC")"
            )
        )
    }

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
                            .disabled(selectedFood == nil && selectedTheater == nil)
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
                        openAMCApp()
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
                    selectedTheater = picked
                    Task {
                        await updateDriveTimes()
                        await loadLiveShowtimes()
                    }
                }
            }
            .sheet(isPresented: $showFoodPicker) {
                PlacePickerSheet(
                    mode: .diningRandomizer,
                    eventCoordinate: selectedTheater?.geoCoordinate,
                    eventName: selectedTheater?.name,
                    proximityMode: proximityMode,
                    maxMiles: 3.5,
                    reviews: reviews
                ) { picked in
                    selectedFood = picked
                    Task { await updateDriveTimes() }
                }
            }
            .sheet(isPresented: $showMapSheet) {
                RouteMapView(
                    origin: locationManager.currentLocation ?? MapSearchService.defaultCoordinate,
                    dinner: selectedFood,
                    event: selectedTheater,
                    order: order,
                    leg1Route: leg1Route,
                    leg2Route: leg2Route,
                    onUpdateDinnerPin: { newCoord in
                        if let current = selectedFood {
                            selectedFood = current.withCustomParkingPin(newCoord)
                            Task { await updateDriveTimes() }
                        }
                    },
                    onUpdateEventPin: { newCoord in
                        if let current = selectedTheater {
                            selectedTheater = current.withCustomParkingPin(newCoord)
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
                Button { openAMCApp() } label: {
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
                                        selectedTheater = PlaceCandidate(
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
                                Text(selectedTheater?.name ?? "Select Your AMC Theater")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(selectedTheater?.address ?? "Tap to pick a nearby AMC location")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)

                    if let theater = selectedTheater,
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
                        subtitle: selectedTheater == nil ? "Pick AMC above" : (liveShowings.isEmpty ? "Tap a time or browse live" : "\(liveShowings.count) movies today")
                    )
                    if let theater = selectedTheater {
                        Button {
                            openLiveShowtimesBrowser(for: theater)
                        } label: {
                            Label("Live List", systemImage: "safari.fill")
                                .font(.caption.bold())
                                .foregroundStyle(DateNightTheme.crimson)
                        }
                    }
                }

                if isLoadingShowtimes {
                    GlassCard {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Loading today's AMC showtimes...")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else if !liveShowings.isEmpty {
                    ForEach(liveShowings) { showing in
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
                                            let isPicked = movieTitle == showing.title && selectedShowtimeLabel == timeStr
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
                    // Clean zero-typing showtime selector + one-tap in-app live showtime sheet
                    GlassCard {
                        VStack(alignment: .leading, spacing: 12) {
                            if let theater = selectedTheater {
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
                                    let isSelected = selectedShowtimeLabel == slot
                                    Button {
                                        selectLiveShowtime(movie: selectedTheater?.name ?? "AMC Movie", timeString: slot)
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

                            DatePicker("Or pick exact time", selection: $showtime, displayedComponents: [.date, .hourAndMinute])
                                .font(.caption.weight(.semibold))

                            if serpAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Divider()
                                DisclosureGroup("Load Live Showtimes Natively (Free Key)", isExpanded: $showShowtimeKeySetup) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text("Paste a free SerpApi key once and every AMC you pick will load today's movies & tappable showtimes right here inside the app:")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)

                                        SecureField("Paste SerpApi key", text: $serpAPIKey)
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
                                            .disabled(serpAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
                    Picker("Eat", selection: $order) {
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

                    Stepper("Meal Time: \(quickMealMinutes) min", value: $quickMealMinutes, in: 30...120, step: 10)
                        .font(.subheadline)
                }
            }

            Button { showFoodPicker = true } label: {
                GlassCard {
                    HStack(spacing: 14) {
                        IconMedallion(systemName: "dice.fill", colors: [.orange, DateNightTheme.rose], size: 46)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(selectedFood?.name ?? "Pick or Spin a Quick Local Bite")
                                .font(.headline.bold())
                                .foregroundStyle(.primary)
                            if let food = selectedFood {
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
                    Text("Showtime \(showtime.formatted(date: .omitted, time: .shortened))")
                        .font(.caption.bold())
                }
                Text(movieTitle.isEmpty ? "Leave Home By" : movieTitle)
                    .font(.subheadline.weight(.medium))
                    .opacity(0.9)
                Text(timeline.leaveHomeAt.formatted(date: .omitted, time: .shortened))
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
                    if let warning = timeline.warning {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.bottom, 10)
                    }

                    ForEach(Array(timeline.steps.enumerated()), id: \.element.id) { index, step in
                        HStack(alignment: .top, spacing: 14) {
                            VStack(spacing: 0) {
                                Circle()
                                    .fill(step.kind == .event ? DateNightTheme.crimson : .orange)
                                    .frame(width: 11, height: 11)
                                    .padding(.top, 4)
                                if index < timeline.steps.count - 1 {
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
                            .padding(.bottom, index < timeline.steps.count - 1 ? 12 : 0)
                            Spacer()
                        }
                    }
                }
            }

            if selectedFood != nil || selectedTheater != nil {
                HStack(spacing: 10) {
                    Button {
                        let first = order == .dinnerThenEvent ? selectedFood : selectedTheater
                        let second = order == .dinnerThenEvent ? selectedTheater : selectedFood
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
                        let first = order == .dinnerThenEvent ? selectedFood : selectedTheater
                        let second = order == .dinnerThenEvent ? selectedTheater : selectedFood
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
            movieTitle = movie
            selectedShowtimeLabel = timeString
            if let parsed = AMCShowtimeService.parseShowtime(timeString, on: selectedDate) {
                showtime = parsed
            }
        }
    }

    private func loadLiveShowtimes() async {
        guard let theater = selectedTheater else { return }
        guard !serpAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            liveShowings = []
            return
        }
        isLoadingShowtimes = true
        defer { isLoadingShowtimes = false }
        liveShowings = await showtimeService.fetchShowtimes(
            theaterName: theater.name,
            address: theater.address,
            serpAPIKey: serpAPIKey
        )
    }

    private func openLiveShowtimesBrowser(for theater: PlaceCandidate) {
        let q = "\(theater.name) showtimes today".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "AMC+showtimes"
        liveBrowserURL = URL(string: "https://www.google.com/search?q=\(q)")
    }

    private func openAMCApp() {
        let appScheme = URL(string: "amctheatres://")!
        let webFallback = URL(string: "https://www.amctheatres.com/movies")!
        if UIApplication.shared.canOpenURL(appScheme) {
            UIApplication.shared.open(appScheme)
        } else {
            UIApplication.shared.open(webFallback)
        }
    }

    private func updateDriveTimes() async {
        let origin = locationManager.currentLocation ?? MapSearchService.defaultCoordinate
        let first = order == .dinnerThenEvent ? selectedFood?.coordinate : selectedTheater?.coordinate
        let second = order == .dinnerThenEvent ? selectedTheater?.coordinate : selectedFood?.coordinate

        if let first {
            let r1 = await searchService.drivingRoute(from: origin, to: first)
            leg1Route = r1.route
            driveToFirstMinutes = r1.minutes
            if let second {
                let r2 = await searchService.drivingRoute(from: first, to: second)
                leg2Route = r2.route
                driveBetweenMinutes = r2.minutes
            }
        }
    }
}
