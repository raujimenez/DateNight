import SwiftUI
import SwiftData
import MapKit
import SafariServices
import UIKit
import DateNightCore

enum NightMode: String, CaseIterable, Identifiable {
    case dateNight = "Date Night"
    case amcMovie = "AMC Movie"

    var id: String { rawValue }
}

private struct PlannerSafariSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

struct DatePlannerView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var scheme
    @Environment(LocationManager.self) private var locationManager
    @Query private var reviews: [FoodReview]
    @Query private var profiles: [CoupleProfile]
    @Query private var favoriteTheaters: [FavoriteTheater]
    @Query(sort: \DatePlan.scheduledDate, order: .reverse) private var savedPlans: [DatePlan]

    @AppStorage("appearanceMode") private var appearanceModeRaw: String = AppearanceMode.system.rawValue
    @AppStorage("googlePlacesAPIKey") private var googlePlacesAPIKey: String = ""
    @AppStorage("serpAPIKey") private var serpAPIKey: String = ""

    @State private var nightMode: NightMode = .dateNight
    @State private var order: DateOrder = .dinnerThenEvent
    @State private var anchor: ScheduleAnchor = .eventStart
    @State private var anchorTime: Date = Calendar.current.date(bySettingHour: 19, minute: 30, second: 0, of: Date()) ?? Date()
    @State private var dinnerDuration: Int = 75
    @State private var eventDuration: Int = 120
    @State private var bufferMinutes: Int = 15
    @State private var proximityMode: DiningProximityMode = .alongTheWay
    @State private var maxMiles: Double = 4.0

    @State private var selectedEvent: PlaceCandidate?
    @State private var selectedDinner: PlaceCandidate?
    @State private var selectedMovieTitle: String = ""
    @State private var selectedShowtimeLabel: String = ""

    @State private var driveToFirstMinutes: Int = 15
    @State private var driveBetweenMinutes: Int = 10
    @State private var leg1Route: MKRoute?
    @State private var leg2Route: MKRoute?

    @State private var isSpinningDinner = false
    @State private var skippedSpinIds: Set<String> = []

    @State private var liveShowings: [MovieShowing] = []
    @State private var isLoadingShowtimes = false
    @State private var liveBrowserURL: URL?

    // Tap-to-edit sheets
    @State private var showEventPicker = false
    @State private var showDinnerPicker = false
    @State private var showMapSheet = false
    @State private var showSavedPlansSheet = false
    @State private var showTimeEditorSheet = false
    @State private var calendarAlertMessage: String?
    @State private var showSavedConfirmation = false

    private let searchService = MapSearchService()
    private let showtimeService = AMCShowtimeService()
    private let calendarService = CalendarService()
    private let quickShowtimeSlots = ["5:15 PM", "6:00 PM", "6:45 PM", "7:15 PM", "7:45 PM", "8:30 PM"]

    private var accentColor: Color {
        nightMode == .amcMovie ? DateNightTheme.crimson : DateNightTheme.rose
    }

    private var eventDisplayName: String {
        if nightMode == .amcMovie && !selectedMovieTitle.isEmpty {
            return "\(selectedMovieTitle) @ \(selectedEvent?.name ?? "AMC")"
        }
        return selectedEvent?.name ?? (nightMode == .amcMovie ? "AMC Movie" : "Event")
    }

    private var computedTimeline: ComputedTimeline {
        TimelineEngine.compute(
            TimelineInput(
                order: order,
                anchor: anchor,
                anchorTime: anchorTime,
                dinnerDurationMinutes: dinnerDuration,
                eventDurationMinutes: eventDuration,
                bufferMinutes: bufferMinutes,
                driveToFirstStopMinutes: driveToFirstMinutes,
                driveBetweenStopsMinutes: driveBetweenMinutes,
                dinnerName: selectedDinner?.name ?? "Dinner",
                eventName: eventDisplayName
            )
        )
    }

    private var orderedStops: (first: PlaceCandidate?, second: PlaceCandidate?) {
        switch order {
        case .dinnerThenEvent: return (selectedDinner, selectedEvent)
        case .eventThenDinner: return (selectedEvent, selectedDinner)
        }
    }

    private var shareSummary: String {
        let header = "\(nightMode.rawValue) (\(order.rawValue))"
        let lines = computedTimeline.steps.map { step in
            let t = step.startTime.formatted(date: .omitted, time: .shortened)
            return "• \(t) — \(step.title) (\(step.subtitle))"
        }
        return ([header] + lines).joined(separator: "\n")
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DateNightBackdrop(accent: accentColor)

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        // 1. Clean Mode Pill Switcher
                        modePillRow

                        // 2. Editorial Tap-to-Edit Time Header (No gradient, clean & eye-catching!)
                        editorialTimeHeader

                        // 3. Connected 2-Stop Itinerary Card (Tap any row to edit!)
                        stopsCard

                        // 4. Clean Tap-to-Edit Timeline
                        timelineSection

                        // 5. Crisp Two-Button Action Row
                        primaryActionRow
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("Tonight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSavedPlansSheet = true } label: {
                        HStack(spacing: 4) {
                            Image(systemName: savedPlans.isEmpty ? "bookmark" : "bookmark.fill")
                            if !savedPlans.isEmpty {
                                Text("\(savedPlans.count)")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                        .foregroundStyle(accentColor)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 14) {
                        ShareLink(item: shareSummary) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        Menu {
                            Button { saveDatePlan() } label: {
                                Label("Save Date Plan", systemImage: "bookmark")
                            }
                            Button { Task { await exportToCalendar() } } label: {
                                Label("Add to Apple Calendar", systemImage: "calendar.badge.plus")
                            }
                            Divider()
                            let current = AppearanceMode(rawValue: appearanceModeRaw) ?? .system
                            Button {
                                appearanceModeRaw = current.next.rawValue
                            } label: {
                                Label("Appearance: \(current.rawValue)", systemImage: current.icon)
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                    .foregroundStyle(accentColor)
                }
            }
            .onChange(of: nightMode) { _, newMode in
                withAnimation(.snappy) {
                    if newMode == .amcMovie {
                        dinnerDuration = 50
                        eventDuration = 135
                        anchor = .eventStart
                        if let fav = favoriteTheaters.first, selectedEvent?.category != "AMC" {
                            selectFavoriteAMC(fav)
                        }
                    } else {
                        dinnerDuration = 75
                        eventDuration = 120
                    }
                }
            }
            .onChange(of: order) { _, _ in
                Task { await recalculateRoutes() }
            }
            .sheet(isPresented: $showTimeEditorSheet) {
                timeEditorSheet
                    .presentationDetents([.medium])
            }
            .sheet(isPresented: $showEventPicker) {
                PlacePickerSheet(
                    mode: nightMode == .amcMovie ? .amcTheaterFinder : .eventFinder,
                    eventCoordinate: nil,
                    proximityMode: proximityMode,
                    maxMiles: maxMiles,
                    reviews: reviews
                ) { picked in
                    selectedEvent = picked
                    selectedMovieTitle = ""
                    Task {
                        await recalculateRoutes()
                        if nightMode == .amcMovie {
                            await loadLiveShowtimes()
                        }
                    }
                }
            }
            .sheet(isPresented: $showDinnerPicker) {
                PlacePickerSheet(
                    mode: .diningRandomizer,
                    eventCoordinate: selectedEvent?.geoCoordinate,
                    eventName: selectedEvent?.name,
                    proximityMode: proximityMode,
                    maxMiles: maxMiles,
                    reviews: reviews
                ) { picked in
                    selectedDinner = picked
                    Task { await recalculateRoutes() }
                }
            }
            .sheet(isPresented: $showMapSheet) {
                RouteMapView(
                    origin: locationManager.currentLocation ?? MapSearchService.defaultCoordinate,
                    dinner: selectedDinner,
                    event: selectedEvent,
                    order: order,
                    leg1Route: leg1Route,
                    leg2Route: leg2Route,
                    onUpdateDinnerPin: { newCoord in
                        if let current = selectedDinner {
                            selectedDinner = current.withCustomParkingPin(newCoord)
                            Task { await recalculateRoutes() }
                        }
                    },
                    onUpdateEventPin: { newCoord in
                        if let current = selectedEvent {
                            selectedEvent = current.withCustomParkingPin(newCoord)
                            Task { await recalculateRoutes() }
                        }
                    }
                )
            }
            .sheet(isPresented: $showSavedPlansSheet) {
                SavedDatePlansSheet(
                    plans: savedPlans,
                    onLoad: { plan in
                        loadSavedPlan(plan)
                        showSavedPlansSheet = false
                    },
                    onDelete: { plan in
                        modelContext.delete(plan)
                    }
                )
            }
            .sheet(isPresented: Binding(
                get: { liveBrowserURL != nil },
                set: { if !$0 { liveBrowserURL = nil } }
            )) {
                if let url = liveBrowserURL {
                    PlannerSafariSheet(url: url).ignoresSafeArea()
                }
            }
            .alert("Calendar", isPresented: Binding(
                get: { calendarAlertMessage != nil },
                set: { if !$0 { calendarAlertMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(calendarAlertMessage ?? "")
            }
            .alert("Date Saved", isPresented: $showSavedConfirmation) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Saved to your bookmarks at the top-left.")
            }
        }
    }

    // MARK: - 1. Clean Mode Pill Switcher

    private var modePillRow: some View {
        HStack(spacing: 8) {
            ForEach(NightMode.allCases) { m in
                let isSelected = nightMode == m
                let pillColor = m == .amcMovie ? DateNightTheme.crimson : DateNightTheme.rose
                Button {
                    withAnimation(.snappy) { nightMode = m }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: m == .amcMovie ? "film" : "sparkles")
                            .font(.caption.weight(.semibold))
                        Text(m.rawValue)
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(isSelected ? pillColor : DateNightTheme.surface(scheme), in: Capsule())
                    .foregroundStyle(isSelected ? .white : .primary)
                    .overlay(
                        Capsule()
                            .strokeBorder(isSelected ? .clear : DateNightTheme.border(scheme), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 2. Editorial Tap-to-Edit Header (Solid, Warm, Eye-Catching)

    private var editorialTimeHeader: some View {
        Button {
            showTimeEditorSheet = true
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    Text("LEAVE BY")
                        .font(.caption.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(accentColor)

                    Spacer()

                    HStack(spacing: 4) {
                        Text(anchorTime.formatted(date: .abbreviated, time: .shortened))
                        Image(systemName: "pencil")
                            .font(.caption2)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(DateNightTheme.surface(scheme), in: Capsule())
                    .overlay(Capsule().strokeBorder(DateNightTheme.border(scheme), lineWidth: 1))
                }

                Text(computedTimeline.leaveHomeAt.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 46, weight: .bold, design: .serif))
                    .foregroundStyle(.primary)
                    .monospacedDigit()

                HStack(spacing: 8) {
                    Label("\(driveToFirstMinutes + driveBetweenMinutes) min drive", systemImage: "car.fill")
                        .foregroundStyle(DateNightTheme.indigo)
                    Text("·").foregroundStyle(.tertiary)
                    Text("Ends \(computedTimeline.finishAt.formatted(date: .omitted, time: .shortened))")
                        .foregroundStyle(.secondary)
                    if let dinner = selectedDinner {
                        Text("·").foregroundStyle(.tertiary)
                        Text(dinner.estimatedCostForTwo)
                            .fontWeight(.semibold)
                            .foregroundStyle(DateNightTheme.sage)
                    }
                }
                .font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. Connected 2-Stop Itinerary Card (Tap Anything to Edit)

    private var stopsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                // Header with 1-tap Order Flip
                HStack {
                    Text("Your Evening")
                        .font(.subheadline.weight(.bold))
                    Spacer()
                    Button {
                        withAnimation(.snappy) {
                            order = (order == .dinnerThenEvent) ? .eventThenDinner : .dinnerThenEvent
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(order.rawValue)
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.caption2.bold())
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(accentColor.opacity(0.11), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                // Event / AMC Stop Row
                VStack(alignment: .leading, spacing: 10) {
                    Button { showEventPicker = true } label: {
                        HStack(spacing: 14) {
                            IconMedallion(
                                systemName: nightMode == .amcMovie ? "film.fill" : "sparkles",
                                colors: [nightMode == .amcMovie ? DateNightTheme.crimson : DateNightTheme.indigo]
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(nightMode == .amcMovie ? "AMC THEATER" : "ACTIVITY")
                                    .font(.caption2.weight(.bold))
                                    .tracking(0.6)
                                    .foregroundStyle(.secondary)
                                Text(selectedEvent?.name ?? (nightMode == .amcMovie ? "Tap to pick AMC" : "Tap to choose event"))
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if let event = selectedEvent {
                                    Text(event.address)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    // AMC Favorites & Showtimes inline when AMC Movie mode is active
                    if nightMode == .amcMovie {
                        if !favoriteTheaters.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(favoriteTheaters) { fav in
                                        Button { selectFavoriteAMC(fav) } label: {
                                            Label(fav.name, systemImage: "star.fill")
                                                .font(.caption2.weight(.semibold))
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 5)
                                                .background(DateNightTheme.crimson.opacity(0.11), in: Capsule())
                                                .foregroundStyle(DateNightTheme.crimson)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        if isLoadingShowtimes {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.mini)
                                Text("Loading showtimes...").font(.caption).foregroundStyle(.secondary)
                            }
                        } else if !liveShowings.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(liveShowings.prefix(8)) { showing in
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(showing.title).font(.caption.weight(.semibold)).lineLimit(1)
                                            HStack(spacing: 4) {
                                                ForEach(showing.times.prefix(3), id: \.self) { t in
                                                    let picked = selectedMovieTitle == showing.title && selectedShowtimeLabel == t
                                                    Button(t) { selectShowtime(movie: showing.title, label: t) }
                                                        .font(.caption2.weight(.semibold).monospacedDigit())
                                                        .padding(.horizontal, 8)
                                                        .padding(.vertical, 4)
                                                        .background(picked ? DateNightTheme.crimson : DateNightTheme.canvas(scheme), in: Capsule())
                                                        .foregroundStyle(picked ? .white : .primary)
                                                }
                                            }
                                        }
                                        .padding(9)
                                        .background(DateNightTheme.canvas(scheme), in: RoundedRectangle(cornerRadius: 12))
                                    }
                                }
                            }
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(quickShowtimeSlots, id: \.self) { slot in
                                        let picked = selectedShowtimeLabel == slot
                                        Button(slot) { selectShowtime(movie: selectedEvent?.name ?? "AMC Movie", label: slot) }
                                            .font(.caption2.weight(.semibold).monospacedDigit())
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(picked ? DateNightTheme.crimson : DateNightTheme.canvas(scheme), in: Capsule())
                                            .foregroundStyle(picked ? .white : .primary)
                                    }
                                }
                            }
                        }

                        HStack(spacing: 14) {
                            Button("Open AMC App") { openAMCApp() }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DateNightTheme.crimson)
                            if let theater = selectedEvent {
                                Button("Live Times") {
                                    let q = "\(theater.name) showtimes today".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "AMC+showtimes"
                                    liveBrowserURL = URL(string: "https://www.google.com/search?q=\(q)")
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DateNightTheme.indigo)

                                if !favoriteTheaters.contains(where: { $0.name == theater.name }) {
                                    Button("Favorite AMC") {
                                        modelContext.insert(
                                            FavoriteTheater(
                                                name: theater.name,
                                                address: theater.address,
                                                latitude: theater.latitude,
                                                longitude: theater.longitude
                                            )
                                        )
                                    }
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if let walletURL = URL(string: "shoebox://") {
                                Link("Wallet", destination: walletURL)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }

                Divider()

                // Dinner Stop Row with Inline Spin & Clean Proximity Toggle
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        Button { showDinnerPicker = true } label: {
                            HStack(spacing: 14) {
                                if let dinner = selectedDinner {
                                    PlaceThumbnailView(place: dinner, size: CGSize(width: 44, height: 44), cornerRadius: 11)
                                } else {
                                    IconMedallion(systemName: "fork.knife", colors: [DateNightTheme.ochre])
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("DINNER")
                                        .font(.caption2.weight(.bold))
                                        .tracking(0.6)
                                        .foregroundStyle(.secondary)
                                    Text(selectedDinner?.name ?? "Tap to pick or spin")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if let dinner = selectedDinner {
                                        Text("\(dinner.estimatedCostForTwo) · \(dinner.address)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    } else {
                                        Text("Skips chains & spots your partner disliked")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task { await quickSpinDinner() }
                        } label: {
                            HStack(spacing: 4) {
                                if isSpinningDinner {
                                    ProgressView().controlSize(.mini).tint(.white)
                                } else {
                                    Image(systemName: "dice.fill")
                                        .font(.caption)
                                }
                                Text("Spin")
                                    .font(.caption.weight(.bold))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(DateNightTheme.ochre, in: Capsule())
                            .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .disabled(isSpinningDinner)
                    }

                    // Subtle inline Near Event / Along the Way pill toggle
                    HStack(spacing: 6) {
                        ForEach(DiningProximityMode.allCases) { mode in
                            let selected = proximityMode == mode
                            Button {
                                withAnimation(.snappy) { proximityMode = mode }
                            } label: {
                                Text(mode.rawValue)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(selected ? DateNightTheme.sage.opacity(0.16) : Color.clear, in: Capsule())
                                    .foregroundStyle(selected ? DateNightTheme.sage : .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                }
            }
        }
    }

    // MARK: - 4. Clean Tap-to-Edit Timeline

    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Schedule")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Edit timing") {
                    showTimeEditorSheet = true
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(accentColor)
            }
            .padding(.horizontal, 4)

            Button { showTimeEditorSheet = true } label: {
                GlassCard {
                    VStack(alignment: .leading, spacing: 0) {
                        if let warning = computedTimeline.warning {
                            Label(warning, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(DateNightTheme.ochre)
                                .padding(.bottom, 12)
                        }

                        ForEach(Array(computedTimeline.steps.enumerated()), id: \.element.id) { index, step in
                            HStack(alignment: .top, spacing: 12) {
                                Text(step.startTime.formatted(date: .omitted, time: .shortened))
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 64, alignment: .leading)
                                    .padding(.top, 2)

                                VStack(spacing: 0) {
                                    Circle()
                                        .fill(colorForStep(step.kind))
                                        .frame(width: 8, height: 8)
                                        .padding(.top, 5)
                                    if index < computedTimeline.steps.count - 1 {
                                        Rectangle()
                                            .fill(DateNightTheme.border(scheme))
                                            .frame(width: 1.5)
                                            .frame(minHeight: 26)
                                    }
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(step.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(step.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.bottom, index < computedTimeline.steps.count - 1 ? 12 : 0)

                                Spacer()
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 5. Clean Primary Actions (No Gradient, Solid Colors)

    private var primaryActionRow: some View {
        HStack(spacing: 10) {
            Menu {
                Button {
                    PlaceCandidate.openMultiStopInAppleMaps(first: orderedStops.first, second: orderedStops.second)
                } label: {
                    Label("Apple Maps (Both Stops)", systemImage: "car.fill")
                }
                Button {
                    PlaceCandidate.openMultiStopInGoogleMaps(first: orderedStops.first, second: orderedStops.second)
                } label: {
                    Label("Google Maps (Both Stops)", systemImage: "map.fill")
                }
            } label: {
                Label("Go · 2 Stops", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(accentColor, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .disabled(selectedDinner == nil && selectedEvent == nil)
            .opacity((selectedDinner == nil && selectedEvent == nil) ? 0.45 : 1)

            Button { showMapSheet = true } label: {
                Label("Parking", systemImage: "binoculars.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DateNightTheme.indigo)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(DateNightTheme.surface(scheme), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(DateNightTheme.border(scheme), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .disabled(selectedDinner == nil && selectedEvent == nil)
            .opacity((selectedDinner == nil && selectedEvent == nil) ? 0.45 : 1)
        }
    }

    // MARK: - Clean Tap-to-Edit Timing Sheet

    private var timeEditorSheet: some View {
        NavigationStack {
            Form {
                Section("Anchor Time") {
                    Picker("Anchor On", selection: $anchor) {
                        ForEach(ScheduleAnchor.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    DatePicker(
                        anchor == .eventStart ? "Event / Showtime" : "Leave Home",
                        selection: $anchorTime,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                }

                Section("Durations & Cushion") {
                    Stepper("Dinner: \(dinnerDuration) min", value: $dinnerDuration, in: 30...150, step: 15)
                    Stepper("Parking buffer: \(bufferMinutes) min", value: $bufferMinutes, in: 0...45, step: 5)
                    Stepper("Event length: \(eventDuration) min", value: $eventDuration, in: 45...240, step: 15)
                }
            }
            .navigationTitle("Edit Timing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showTimeEditorSheet = false }
                        .tint(accentColor)
                }
            }
        }
    }

    // MARK: - Helpers

    private func colorForStep(_ kind: TimelineStepKind) -> Color {
        switch kind {
        case .depart: return DateNightTheme.sage
        case .dinner: return DateNightTheme.ochre
        case .drive, .buffer: return accentColor
        case .event: return nightMode == .amcMovie ? DateNightTheme.crimson : DateNightTheme.indigo
        }
    }

    private func quickSpinDinner() async {
        isSpinningDinner = true
        defer { isSpinningDinner = false }

        let center = locationManager.currentLocation ?? MapSearchService.defaultCoordinate
        let originGeo = locationManager.currentGeoCoordinate ?? GeoCoordinate(latitude: center.latitude, longitude: center.longitude)
        let eventGeo = selectedEvent?.geoCoordinate ?? originGeo

        if let spots = try? await searchService.searchDining(
            query: "restaurant",
            origin: originGeo,
            event: eventGeo,
            mode: proximityMode,
            maxMiles: maxMiles,
            googlePlacesAPIKey: googlePlacesAPIKey
        ), !spots.isEmpty {
            let candidates = spots.map { place -> RandomizerCandidate in
                let rev = reviews.first { $0.placeId == place.id || $0.placeName.caseInsensitiveCompare(place.name) == .orderedSame }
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
            let pick = RandomizerEngine.pickRandom(
                from: candidates,
                options: RandomizerOptions(newSpotsOnly: true, localOnly: true, excludeIds: skippedSpinIds),
                using: &rng
            ) ?? candidates.first

            if let pick, let match = spots.first(where: { $0.id == pick.id }) {
                skippedSpinIds.insert(match.id)
                withAnimation(.snappy) { selectedDinner = match }
                await recalculateRoutes()
            }
        }
    }

    private func selectFavoriteAMC(_ fav: FavoriteTheater) {
        selectedEvent = PlaceCandidate(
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
            await recalculateRoutes()
            await loadLiveShowtimes()
        }
    }

    private func selectShowtime(movie: String, label: String) {
        selectedMovieTitle = movie
        selectedShowtimeLabel = label
        if let parsed = AMCShowtimeService.parseShowtime(label, on: anchorTime) {
            anchorTime = parsed
        }
    }

    private func loadLiveShowtimes() async {
        guard let theater = selectedEvent else { return }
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

    private func openAMCApp() {
        let appScheme = URL(string: "amctheatres://")!
        let webFallback = URL(string: "https://www.amctheatres.com/movies")!
        if UIApplication.shared.canOpenURL(appScheme) {
            UIApplication.shared.open(appScheme)
        } else {
            UIApplication.shared.open(webFallback)
        }
    }

    private func recalculateRoutes() async {
        let origin = locationManager.currentLocation ?? MapSearchService.defaultCoordinate
        if let first = orderedStops.first?.coordinate {
            let res1 = await searchService.drivingRoute(from: origin, to: first)
            leg1Route = res1.route
            driveToFirstMinutes = res1.minutes

            if let second = orderedStops.second?.coordinate {
                let res2 = await searchService.drivingRoute(from: first, to: second)
                leg2Route = res2.route
                driveBetweenMinutes = res2.minutes
            }
        }
    }

    private func exportToCalendar() async {
        let title = "\(selectedDinner?.name ?? "Dinner") + \(eventDisplayName)"
        let location = selectedEvent?.address ?? selectedDinner?.address ?? ""
        do {
            try await calendarService.addDateToCalendar(
                title: title,
                timeline: computedTimeline,
                location: location
            )
            calendarAlertMessage = "Added to Apple Calendar!"
        } catch {
            calendarAlertMessage = error.localizedDescription
        }
    }

    private func saveDatePlan() {
        let plan = DatePlan(
            title: "\(selectedDinner?.name ?? "Dinner") & \(eventDisplayName)",
            scheduledDate: anchorTime,
            order: order,
            anchor: anchor,
            isMovieDate: nightMode == .amcMovie,
            dinnerName: selectedDinner?.name ?? "",
            dinnerAddress: selectedDinner?.address ?? "",
            dinnerLatitude: selectedDinner?.latitude ?? 0,
            dinnerLongitude: selectedDinner?.longitude ?? 0,
            dinnerDurationMinutes: dinnerDuration,
            eventName: selectedEvent?.name ?? "",
            eventAddress: selectedEvent?.address ?? "",
            eventLatitude: selectedEvent?.latitude ?? 0,
            eventLongitude: selectedEvent?.longitude ?? 0,
            eventDurationMinutes: eventDuration,
            movieTitle: selectedMovieTitle,
            bufferMinutes: bufferMinutes,
            driveToFirstMinutes: driveToFirstMinutes,
            driveBetweenMinutes: driveBetweenMinutes
        )
        modelContext.insert(plan)
        showSavedConfirmation = true
    }

    private func loadSavedPlan(_ plan: DatePlan) {
        nightMode = plan.isMovieDate ? .amcMovie : .dateNight
        order = plan.order
        anchor = plan.anchor
        anchorTime = plan.scheduledDate
        dinnerDuration = plan.dinnerDurationMinutes
        eventDuration = plan.eventDurationMinutes
        bufferMinutes = plan.bufferMinutes
        driveToFirstMinutes = plan.driveToFirstMinutes
        driveBetweenMinutes = plan.driveBetweenMinutes
        selectedMovieTitle = plan.movieTitle

        if !plan.dinnerName.isEmpty {
            selectedDinner = PlaceCandidate(
                id: "saved-dinner-\(plan.id.uuidString)",
                name: plan.dinnerName,
                category: "Restaurant",
                address: plan.dinnerAddress,
                latitude: plan.dinnerLatitude,
                longitude: plan.dinnerLongitude,
                phoneNumber: nil,
                url: nil,
                distanceMiles: nil,
                detourMiles: nil,
                isChain: false
            )
        }
        if !plan.eventName.isEmpty {
            selectedEvent = PlaceCandidate(
                id: "saved-event-\(plan.id.uuidString)",
                name: plan.eventName,
                category: plan.isMovieDate ? "AMC" : "Event",
                address: plan.eventAddress,
                latitude: plan.eventLatitude,
                longitude: plan.eventLongitude,
                phoneNumber: nil,
                url: nil,
                distanceMiles: nil,
                detourMiles: nil,
                isChain: false
            )
        }
        Task { await recalculateRoutes() }
    }
}

struct SavedDatePlansSheet: View {
    @Environment(\.dismiss) private var dismiss

    let plans: [DatePlan]
    let onLoad: (DatePlan) -> Void
    let onDelete: (DatePlan) -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                DateNightBackdrop()

                if plans.isEmpty {
                    ContentUnavailableView(
                        "No Saved Dates",
                        systemImage: "bookmark",
                        description: Text("Save a date from the ••• menu and it'll appear here.")
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(plans) { plan in
                                Button { onLoad(plan) } label: {
                                    GlassCard {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack {
                                                Text(plan.scheduledDate.formatted(date: .abbreviated, time: .shortened))
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(DateNightTheme.rose)
                                                Spacer()
                                                Text(plan.order.rawValue)
                                                    .font(.caption2.weight(.medium))
                                                    .foregroundStyle(.secondary)
                                            }
                                            Text(plan.title)
                                                .font(.headline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                            if !plan.dinnerAddress.isEmpty {
                                                Text(plan.dinnerAddress)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                            HStack {
                                                Text("Tap to load")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(DateNightTheme.indigo)
                                                Spacer()
                                                Button(role: .destructive) {
                                                    onDelete(plan)
                                                } label: {
                                                    Image(systemName: "trash")
                                                        .font(.caption)
                                                }
                                            }
                                            .padding(.top, 2)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(18)
                    }
                }
            }
            .navigationTitle("Saved Dates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
