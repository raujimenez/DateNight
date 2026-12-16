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
    @Environment(APIKeySettings.self) private var apiKeys

    @State private var proximityMode: DiningProximityMode = .alongTheWay
    @State private var maxMiles: Double = 4.0



    @State private var isSpinningDinner = false
    @State private var skippedSpinIds: Set<String> = []

    @State private var liveBrowserURL: URL?

    // Tap-to-edit sheets
    @State private var vm = ItineraryViewModel(
        anchorTime: Calendar.current.date(bySettingHour: 19, minute: 30, second: 0, of: Date()) ?? Date(),
        dinnerDuration: 75,
        eventDuration: 120,
        bufferMinutes: 15,
        driveBetweenMinutes: 10,
        defaultDinnerName: "Dinner"
    )

    @State private var showEventPicker = false
    @State private var showDinnerPicker = false
    @State private var showMapSheet = false
    @State private var showSavedPlansSheet = false
    @State private var showTimeEditorSheet = false
    @State private var calendarAlertMessage: String?
    @State private var showSavedConfirmation = false

    private let searchService = MapSearchService()
    private let calendarService = CalendarService()
    private let quickShowtimeSlots = ["5:15 PM", "6:00 PM", "6:45 PM", "7:15 PM", "7:45 PM", "8:30 PM"]

    private var accentColor: Color {
        vm.nightMode == .amcMovie ? DateNightTheme.crimson : DateNightTheme.rose
    }

    private var shareSummary: String {
        let header = "\(vm.nightMode.rawValue) (\(vm.order.rawValue))"
        let lines = vm.timeline.steps.map { step in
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
                        LocationFallbackBanner()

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
            .onChange(of: vm.nightMode) { _, newMode in
                withAnimation(.snappy) {
                    if newMode == .amcMovie {
                        vm.dinnerDuration = 50
                        vm.eventDuration = 135
                        vm.anchor = .eventStart
                        if let fav = favoriteTheaters.first, vm.selectedEvent?.category != "AMC" {
                            selectFavoriteAMC(fav)
                        }
                    } else {
                        vm.dinnerDuration = 75
                        vm.eventDuration = 120
                    }
                }
            }
            .onChange(of: vm.order) { _, _ in
                Task { await recalculateRoutes() }
            }
            .sheet(isPresented: $showTimeEditorSheet) {
                timeEditorSheet
                    .presentationDetents([.medium])
            }
            .sheet(isPresented: $showEventPicker) {
                PlacePickerSheet(
                    mode: vm.nightMode == .amcMovie ? .amcTheaterFinder : .eventFinder,
                    eventCoordinate: nil,
                    proximityMode: proximityMode,
                    maxMiles: maxMiles,
                    reviews: reviews
                ) { picked in
                    vm.selectedEvent = picked
                    vm.movieTitle = ""
                    Task {
                        await recalculateRoutes()
                        if vm.nightMode == .amcMovie {
                            await loadLiveShowtimes()
                        }
                    }
                }
            }
            .sheet(isPresented: $showDinnerPicker) {
                PlacePickerSheet(
                    mode: .diningRandomizer,
                    eventCoordinate: vm.selectedEvent?.geoCoordinate,
                    eventName: vm.selectedEvent?.name,
                    proximityMode: proximityMode,
                    maxMiles: maxMiles,
                    reviews: reviews
                ) { picked in
                    vm.selectedDinner = picked
                    Task { await recalculateRoutes() }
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
                            Task { await recalculateRoutes() }
                        }
                    },
                    onUpdateEventPin: { newCoord in
                        if let current = vm.selectedEvent {
                            vm.selectedEvent = current.withCustomParkingPin(newCoord)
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
                let isSelected = vm.nightMode == m
                let pillColor = m == .amcMovie ? DateNightTheme.crimson : DateNightTheme.rose
                Button {
                    withAnimation(.snappy) { vm.nightMode = m }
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
                        Text(vm.anchorTime.formatted(date: .abbreviated, time: .shortened))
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

                Text(vm.timeline.leaveHomeAt.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 46, weight: .bold, design: .serif))
                    .foregroundStyle(.primary)
                    .monospacedDigit()

                HStack(spacing: 8) {
                    Label("\(vm.driveToFirstMinutes + vm.driveBetweenMinutes) min drive", systemImage: "car.fill")
                        .foregroundStyle(DateNightTheme.indigo)
                    Text("·").foregroundStyle(.tertiary)
                    Text("Ends \(vm.timeline.finishAt.formatted(date: .omitted, time: .shortened))")
                        .foregroundStyle(.secondary)
                    if let dinner = vm.selectedDinner {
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
                            vm.order = (vm.order == .dinnerThenEvent) ? .eventThenDinner : .dinnerThenEvent
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(vm.order.rawValue)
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
                                systemName: vm.nightMode == .amcMovie ? "film.fill" : "sparkles",
                                colors: [vm.nightMode == .amcMovie ? DateNightTheme.crimson : DateNightTheme.indigo]
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(vm.nightMode == .amcMovie ? "AMC THEATER" : "ACTIVITY")
                                    .font(.caption2.weight(.bold))
                                    .tracking(0.6)
                                    .foregroundStyle(.secondary)
                                Text(vm.selectedEvent?.name ?? (vm.nightMode == .amcMovie ? "Tap to pick AMC" : "Tap to choose event"))
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if let event = vm.selectedEvent {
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
                    if vm.nightMode == .amcMovie {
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

                        if vm.isLoadingShowtimes {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.mini)
                                Text("Loading showtimes...").font(.caption).foregroundStyle(.secondary)
                            }
                        } else if !vm.liveShowings.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(vm.liveShowings.prefix(8)) { showing in
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(showing.title).font(.caption.weight(.semibold)).lineLimit(1)
                                            HStack(spacing: 4) {
                                                ForEach(showing.times.prefix(3), id: \.self) { t in
                                                    let picked = vm.movieTitle == showing.title && vm.showtimeLabel == t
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
                                        let picked = vm.showtimeLabel == slot
                                        Button(slot) { selectShowtime(movie: vm.selectedEvent?.name ?? "AMC Movie", label: slot) }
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
                            Button("Open AMC App") { AMCLauncher.open() }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DateNightTheme.crimson)
                            if let theater = vm.selectedEvent {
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
                                if let dinner = vm.selectedDinner {
                                    PlaceThumbnailView(place: dinner, size: CGSize(width: 44, height: 44), cornerRadius: 11)
                                } else {
                                    IconMedallion(systemName: "fork.knife", colors: [DateNightTheme.ochre])
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("DINNER")
                                        .font(.caption2.weight(.bold))
                                        .tracking(0.6)
                                        .foregroundStyle(.secondary)
                                    Text(vm.selectedDinner?.name ?? "Tap to pick or spin")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if let dinner = vm.selectedDinner {
                                        Text("\(dinner.estimatedCostForTwo) · \(dinner.address)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    } else {
                                        Text("Skips chains & spots she disliked")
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
                        if let warning = vm.timeline.warning {
                            Label(warning, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(DateNightTheme.ochre)
                                .padding(.bottom, 12)
                        }

                        ForEach(Array(vm.timeline.steps.enumerated()), id: \.element.id) { index, step in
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
                                    if index < vm.timeline.steps.count - 1 {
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
                                .padding(.bottom, index < vm.timeline.steps.count - 1 ? 12 : 0)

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
                    PlaceCandidate.openMultiStopInAppleMaps(first: vm.orderedStops.first, second: vm.orderedStops.second)
                } label: {
                    Label("Apple Maps (Both Stops)", systemImage: "car.fill")
                }
                Button {
                    PlaceCandidate.openMultiStopInGoogleMaps(first: vm.orderedStops.first, second: vm.orderedStops.second)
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
            .disabled(vm.selectedDinner == nil && vm.selectedEvent == nil)
            .opacity((vm.selectedDinner == nil && vm.selectedEvent == nil) ? 0.45 : 1)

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
            .disabled(vm.selectedDinner == nil && vm.selectedEvent == nil)
            .opacity((vm.selectedDinner == nil && vm.selectedEvent == nil) ? 0.45 : 1)
        }
    }

    // MARK: - Clean Tap-to-Edit Timing Sheet

    private var timeEditorSheet: some View {
        NavigationStack {
            Form {
                Section("Anchor Time") {
                    Picker("Anchor On", selection: $vm.anchor) {
                        ForEach(ScheduleAnchor.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    DatePicker(
                        vm.anchor == .eventStart ? "Event / Showtime" : "Leave Home",
                        selection: $vm.anchorTime,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                }

                Section("Durations & Cushion") {
                    Stepper("Dinner: \(vm.dinnerDuration) min", value: $vm.dinnerDuration, in: 30...150, step: 15)
                    Stepper("Parking buffer: \(vm.bufferMinutes) min", value: $vm.bufferMinutes, in: 0...45, step: 5)
                    Stepper("Event length: \(vm.eventDuration) min", value: $vm.eventDuration, in: 45...240, step: 15)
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
        case .event: return vm.nightMode == .amcMovie ? DateNightTheme.crimson : DateNightTheme.indigo
        }
    }

    private func quickSpinDinner() async {
        isSpinningDinner = true
        defer { isSpinningDinner = false }

        let center = locationManager.effectiveOrigin
        let originGeo = locationManager.currentGeoCoordinate ?? GeoCoordinate(latitude: center.latitude, longitude: center.longitude)
        let eventGeo = vm.selectedEvent?.geoCoordinate ?? originGeo

        if let spots = try? await searchService.searchDining(
            query: "restaurant",
            origin: originGeo,
            event: eventGeo,
            mode: proximityMode,
            maxMiles: maxMiles,
            googlePlacesAPIKey: apiKeys.googlePlacesAPIKey
        ), !spots.isEmpty {
            let candidates = spots.map { place -> RandomizerCandidate in
                let rev = reviews.first { $0.placeId == place.id || $0.placeName.caseInsensitiveCompare(place.name) == .orderedSame }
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
            let pick = RandomizerEngine.pickRandom(
                from: candidates,
                options: RandomizerOptions(newSpotsOnly: true, localOnly: true, excludeIds: skippedSpinIds),
                using: &rng
            ) ?? candidates.first

            if let pick, let match = spots.first(where: { $0.id == pick.id }) {
                skippedSpinIds.insert(match.id)
                withAnimation(.snappy) { vm.selectedDinner = match }
                await recalculateRoutes()
            }
        }
    }

    private func selectFavoriteAMC(_ fav: FavoriteTheater) {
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
            await recalculateRoutes()
            await loadLiveShowtimes()
        }
    }

    private func selectShowtime(movie: String, label: String) {
        vm.movieTitle = movie
        vm.showtimeLabel = label
        if let parsed = AMCShowtimeService.parseShowtime(label, on: vm.anchorTime) {
            vm.anchorTime = parsed
        }
    }

    private func loadLiveShowtimes() async {
        await vm.loadLiveShowtimes(serpAPIKey: apiKeys.serpAPIKey)
    }

    private func recalculateRoutes() async {
        await vm.recalculateRoutes(from: locationManager.effectiveOrigin)
    }

    private func exportToCalendar() async {
        let title = "\(vm.selectedDinner?.name ?? "Dinner") + \(vm.eventDisplayName)"
        let location = vm.selectedEvent?.address ?? vm.selectedDinner?.address ?? ""
        do {
            try await calendarService.addDateToCalendar(
                title: title,
                timeline: vm.timeline,
                location: location
            )
            calendarAlertMessage = "Added to Apple Calendar!"
        } catch {
            calendarAlertMessage = error.localizedDescription
        }
    }

    private func saveDatePlan() {
        let plan = DatePlan(
            title: "\(vm.selectedDinner?.name ?? "Dinner") & \(vm.eventDisplayName)",
            scheduledDate: vm.anchorTime,
            order: vm.order,
            anchor: vm.anchor,
            isMovieDate: vm.nightMode == .amcMovie,
            dinnerName: vm.selectedDinner?.name ?? "",
            dinnerAddress: vm.selectedDinner?.address ?? "",
            dinnerLatitude: vm.selectedDinner?.latitude ?? 0,
            dinnerLongitude: vm.selectedDinner?.longitude ?? 0,
            dinnerDurationMinutes: vm.dinnerDuration,
            eventName: vm.selectedEvent?.name ?? "",
            eventAddress: vm.selectedEvent?.address ?? "",
            eventLatitude: vm.selectedEvent?.latitude ?? 0,
            eventLongitude: vm.selectedEvent?.longitude ?? 0,
            eventDurationMinutes: vm.eventDuration,
            movieTitle: vm.movieTitle,
            bufferMinutes: vm.bufferMinutes,
            driveToFirstMinutes: vm.driveToFirstMinutes,
            driveBetweenMinutes: vm.driveBetweenMinutes
        )
        modelContext.insert(plan)
        showSavedConfirmation = true
    }

    private func loadSavedPlan(_ plan: DatePlan) {
        vm.nightMode = plan.isMovieDate ? .amcMovie : .dateNight
        vm.order = plan.order
        vm.anchor = plan.anchor
        vm.anchorTime = plan.scheduledDate
        vm.dinnerDuration = plan.dinnerDurationMinutes
        vm.eventDuration = plan.eventDurationMinutes
        vm.bufferMinutes = plan.bufferMinutes
        vm.driveToFirstMinutes = plan.driveToFirstMinutes
        vm.driveBetweenMinutes = plan.driveBetweenMinutes
        vm.movieTitle = plan.movieTitle

        if !plan.dinnerName.isEmpty {
            vm.selectedDinner = PlaceCandidate(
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
            vm.selectedEvent = PlaceCandidate(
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
