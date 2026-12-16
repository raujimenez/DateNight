import SwiftUI
import MapKit
import Observation
import DateNightCore

/// Shared state for a two-stop date itinerary (dinner + event/movie): stops, order, timing inputs,
/// driving routes, the computed timeline and live showtime loading.
/// Used by both the Tonight planner and the AMC movie flow.
@MainActor
@Observable
final class ItineraryViewModel {
    var nightMode: NightMode = .dateNight
    var order: DateOrder = .dinnerThenEvent
    var anchor: ScheduleAnchor = .eventStart
    var anchorTime: Date
    var dinnerDuration: Int
    var eventDuration: Int
    var bufferMinutes: Int

    var selectedEvent: PlaceCandidate?
    var selectedDinner: PlaceCandidate?
    var movieTitle: String = ""
    var showtimeLabel: String = ""

    var driveToFirstMinutes: Int = 15
    var driveBetweenMinutes: Int
    var leg1Route: MKRoute?
    var leg2Route: MKRoute?

    var liveShowings: [MovieShowing] = []
    var isLoadingShowtimes = false

    private let defaultDinnerName: String
    @ObservationIgnored private let searchService = MapSearchService()
    @ObservationIgnored private let showtimeService = AMCShowtimeService()

    init(nightMode: NightMode = .dateNight,
         anchorTime: Date,
         dinnerDuration: Int,
         eventDuration: Int,
         bufferMinutes: Int,
         driveBetweenMinutes: Int,
         defaultDinnerName: String) {
        self.nightMode = nightMode
        self.anchorTime = anchorTime
        self.dinnerDuration = dinnerDuration
        self.eventDuration = eventDuration
        self.bufferMinutes = bufferMinutes
        self.driveBetweenMinutes = driveBetweenMinutes
        self.defaultDinnerName = defaultDinnerName
    }

    var eventDisplayName: String {
        if nightMode == .amcMovie && !movieTitle.isEmpty {
            return "\(movieTitle) @ \(selectedEvent?.name ?? "AMC")"
        }
        return selectedEvent?.name ?? (nightMode == .amcMovie ? "AMC Movie" : "Event")
    }

    var timeline: ComputedTimeline {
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
                dinnerName: selectedDinner?.name ?? defaultDinnerName,
                eventName: eventDisplayName
            )
        )
    }

    var orderedStops: (first: PlaceCandidate?, second: PlaceCandidate?) {
        switch order {
        case .dinnerThenEvent: return (selectedDinner, selectedEvent)
        case .eventThenDinner: return (selectedEvent, selectedDinner)
        }
    }

    func recalculateRoutes(from origin: CLLocationCoordinate2D) async {
        let stops = orderedStops
        let legs = await searchService.drivingLegs(from: origin, first: stops.first?.coordinate, second: stops.second?.coordinate)
        if let r = legs.leg1Route { leg1Route = r }
        if let m = legs.driveToFirstMinutes { driveToFirstMinutes = m }
        if let r = legs.leg2Route { leg2Route = r }
        if let m = legs.driveBetweenMinutes { driveBetweenMinutes = m }
    }

    func loadLiveShowtimes(serpAPIKey: String) async {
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
}
