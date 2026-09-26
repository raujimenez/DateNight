import Foundation
import Testing
@testable import DateNightCore

@Suite("DateNightCore Tests")
struct DateNightCoreTests {

    @Test("Dinner then Event anchored on event start calculates leave-home time backward")
    func testDinnerThenEventBackward() {
        let eventStart = Date(timeIntervalSince1970: 1_800_000_000) // fixed reference timestamp
        let now = eventStart.addingTimeInterval(-5 * 3600)

        let input = TimelineInput(
            order: .dinnerThenEvent,
            anchor: .eventStart,
            anchorTime: eventStart,
            dinnerDurationMinutes: 75,
            eventDurationMinutes: 120,
            bufferMinutes: 15,
            driveToFirstStopMinutes: 20,
            driveBetweenStopsMinutes: 10,
            dinnerName: "Noodle House",
            eventName: "AMC Parks at Arlington"
        )

        let timeline = TimelineEngine.compute(input, now: now)
        // Total time before event = 15 (buffer) + 10 (drive between) + 75 (dinner) + 20 (drive to dinner) = 120 min
        let expectedLeave = eventStart.addingTimeInterval(-120 * 60)
        #expect(timeline.leaveHomeAt == expectedLeave)
        #expect(timeline.steps.count == 4)
        #expect(timeline.warning == nil)
    }

    @Test("Tight schedule triggers warning when leave time is in the past")
    func testTightScheduleWarning() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let eventStart = now.addingTimeInterval(30 * 60) // only 30 min from now

        let input = TimelineInput(
            order: .dinnerThenEvent,
            anchor: .eventStart,
            anchorTime: eventStart,
            dinnerDurationMinutes: 75,
            bufferMinutes: 15,
            driveToFirstStopMinutes: 15,
            driveBetweenStopsMinutes: 10
        )

        let timeline = TimelineEngine.compute(input, now: now)
        #expect(timeline.warning != nil)
    }

    @Test("En-route proximity allows stops along the corridor with minimal detour")
    func testEnRouteProximity() {
        // Euless -> Dallas corridor roughly along 183
        let home = GeoCoordinate(latitude: 32.8371, longitude: -97.0819)
        let event = GeoCoordinate(latitude: 32.7875, longitude: -96.8085)
        let onTheWay = GeoCoordinate(latitude: 32.8150, longitude: -96.9450)
        let wayOffRoute = GeoCoordinate(latitude: 33.1500, longitude: -97.1000)

        #expect(RouteProximityEngine.isConvenient(
            candidate: onTheWay,
            origin: home,
            event: event,
            mode: .alongTheWay,
            maxMiles: 3.0
        ))
        #expect(!RouteProximityEngine.isConvenient(
            candidate: wayOffRoute,
            origin: home,
            event: event,
            mode: .alongTheWay,
            maxMiles: 3.0
        ))
    }

    @Test("Randomizer respects New Spots Only, Local Only, and Partner Skip")
    func testRandomizerFiltering() {
        let spots = [
            RandomizerCandidate(id: "1", name: "Chili's", category: "American", isChain: true),
            RandomizerCandidate(id: "2", name: "Old Favorite", category: "Tacos", previouslyVisited: true),
            RandomizerCandidate(id: "3", name: "Partner Disliked", category: "Sushi", partnerSentiment: .skip),
            RandomizerCandidate(id: "4", name: "Hidden Gem Ramen", category: "Ramen", isChain: false, previouslyVisited: false)
        ]

        let eligible = RandomizerEngine.eligibleCandidates(
            from: spots,
            options: RandomizerOptions(newSpotsOnly: true, localOnly: true)
        )
        #expect(eligible.map(\.id) == ["4"])
    }
}
