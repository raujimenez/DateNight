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
        // Suburb -> downtown corridor along a highway
        let home = GeoCoordinate(latitude: 32.7473, longitude: -97.0945)
        let event = GeoCoordinate(latitude: 32.7767, longitude: -96.7970)
        let onTheWay = GeoCoordinate(latitude: 32.7620, longitude: -96.9458)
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

    // MARK: - TimelineEngine

    private func baseInput(
        order: DateOrder,
        anchor: ScheduleAnchor,
        at time: Date,
        buffer: Int = 15
    ) -> TimelineInput {
        TimelineInput(
            order: order,
            anchor: anchor,
            anchorTime: time,
            dinnerDurationMinutes: 60,
            eventDurationMinutes: 90,
            bufferMinutes: buffer,
            driveToFirstStopMinutes: 20,
            driveBetweenStopsMinutes: 10,
            dinnerName: "Dinner Spot",
            eventName: "Show"
        )
    }

    private let ref = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Departure anchor, dinner then event, works forward")
    func testDepartureDinnerThenEvent() {
        let timeline = TimelineEngine.compute(
            baseInput(order: .dinnerThenEvent, anchor: .departure, at: ref),
            now: ref.addingTimeInterval(-3600)
        )
        #expect(timeline.leaveHomeAt == ref)
        #expect(timeline.steps.map(\.kind) == [.depart, .dinner, .drive, .event])
        // 20 drive + 60 dinner + 10 drive + 15 buffer = 105 min until event starts
        #expect(timeline.steps[3].startTime == ref.addingTimeInterval(105 * 60))
        #expect(timeline.finishAt == ref.addingTimeInterval((105 + 90) * 60))
        #expect(timeline.warning == nil)
    }

    @Test("Departure anchor, event then dinner, works forward")
    func testDepartureEventThenDinner() {
        let timeline = TimelineEngine.compute(
            baseInput(order: .eventThenDinner, anchor: .departure, at: ref),
            now: ref.addingTimeInterval(-3600)
        )
        #expect(timeline.leaveHomeAt == ref)
        #expect(timeline.steps.map(\.kind) == [.depart, .event, .drive, .dinner])
        // event starts after 20 drive + 15 buffer
        #expect(timeline.steps[1].startTime == ref.addingTimeInterval(35 * 60))
        // event ends +90, drive 10, dinner 60
        #expect(timeline.finishAt == ref.addingTimeInterval((35 + 90 + 10 + 60) * 60))
    }

    @Test("Event then dinner anchored on event start works backward for departure")
    func testEventThenDinnerEventStart() {
        let timeline = TimelineEngine.compute(
            baseInput(order: .eventThenDinner, anchor: .eventStart, at: ref),
            now: ref.addingTimeInterval(-3600)
        )
        // leave = event start - buffer(15) - drive(20)
        #expect(timeline.leaveHomeAt == ref.addingTimeInterval(-35 * 60))
        #expect(timeline.steps.map(\.kind) == [.depart, .event, .drive, .dinner])
        #expect(timeline.steps[1].startTime == ref)
        #expect(timeline.finishAt == ref.addingTimeInterval((90 + 10 + 60) * 60))
    }

    @Test("Low parking buffer produces a warning when the schedule is otherwise fine")
    func testLowBufferWarning() {
        let now = ref.addingTimeInterval(-3600)
        let low = TimelineEngine.compute(baseInput(order: .dinnerThenEvent, anchor: .departure, at: ref, buffer: 5), now: now)
        #expect(low.warning?.contains("buffer") == true)

        let ok = TimelineEngine.compute(baseInput(order: .dinnerThenEvent, anchor: .departure, at: ref, buffer: 10), now: now)
        #expect(ok.warning == nil)
    }

    @Test("TimelineInput clamps negative and too-short durations")
    func testTimelineInputClamping() {
        let input = TimelineInput(
            order: .dinnerThenEvent,
            anchor: .departure,
            anchorTime: ref,
            dinnerDurationMinutes: 1,
            eventDurationMinutes: -50,
            bufferMinutes: -5,
            driveToFirstStopMinutes: -1,
            driveBetweenStopsMinutes: -20
        )
        #expect(input.dinnerDurationMinutes == 15)
        #expect(input.eventDurationMinutes == 15)
        #expect(input.bufferMinutes == 0)
        #expect(input.driveToFirstStopMinutes == 0)
        #expect(input.driveBetweenStopsMinutes == 0)
    }

    // MARK: - RandomizerEngine

    /// Deterministic generator (SplitMix64) so weighted picks are reproducible.
    struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    @Test("pickRandom returns nil for an empty pool")
    func testPickRandomEmptyPool() {
        var rng = SeededGenerator(seed: 1)
        #expect(RandomizerEngine.pickRandom(from: [], options: RandomizerOptions(), using: &rng) == nil)

        // Everything filtered out is also an empty pool.
        let all = [RandomizerCandidate(id: "a", name: "A", category: "x", isChain: true)]
        #expect(RandomizerEngine.pickRandom(from: all, options: RandomizerOptions(localOnly: true), using: &rng) == nil)
    }

    @Test("excludeIds removes candidates from the pool")
    func testExcludeIds() {
        let all = [
            RandomizerCandidate(id: "a", name: "A", category: "x"),
            RandomizerCandidate(id: "b", name: "B", category: "x")
        ]
        let eligible = RandomizerEngine.eligibleCandidates(
            from: all,
            options: RandomizerOptions(excludeIds: ["a"])
        )
        #expect(eligible.map(\.id) == ["b"])

        var rng = SeededGenerator(seed: 7)
        for _ in 0..<20 {
            let pick = RandomizerEngine.pickRandom(from: all, options: RandomizerOptions(excludeIds: ["a"]), using: &rng)
            #expect(pick?.id == "b")
        }
    }

    @Test("coupleWeight blends both sentiments and zeroes out on skip")
    func testCoupleWeight() {
        let unknown = RandomizerCandidate(id: "u", name: "U", category: "x")
        #expect(RandomizerEngine.coupleWeight(for: unknown) == 1.2)

        let loved = RandomizerCandidate(id: "l", name: "L", category: "x", yourSentiment: .loved, partnerSentiment: .loved)
        #expect(RandomizerEngine.coupleWeight(for: loved) == 2.5)

        let skipped = RandomizerCandidate(id: "s", name: "S", category: "x", yourSentiment: .loved, partnerSentiment: .skip)
        #expect(RandomizerEngine.coupleWeight(for: skipped) == 0)
    }

    @Test("pickRandom favors higher-weighted candidates (seeded)")
    func testPickRandomWeighting() {
        let all = [
            RandomizerCandidate(id: "loved", name: "Loved", category: "x", yourSentiment: .loved, partnerSentiment: .loved), // 2.5
            RandomizerCandidate(id: "meh", name: "Meh", category: "x", yourSentiment: .meh, partnerSentiment: .meh) // 0.6
        ]
        let options = RandomizerOptions(newSpotsOnly: false, localOnly: false)
        var rng = SeededGenerator(seed: 42)
        var counts: [String: Int] = [:]
        for _ in 0..<2000 {
            if let pick = RandomizerEngine.pickRandom(from: all, options: options, using: &rng) {
                counts[pick.id, default: 0] += 1
            }
        }
        let lovedShare = Double(counts["loved", default: 0]) / 2000.0
        // Expected share is 2.5 / 3.1 ~= 0.806
        #expect(lovedShare > 0.75 && lovedShare < 0.86)
        #expect(counts["meh", default: 0] > 0)
    }

    @Test("looksLikeChain uses case-insensitive substring matching")
    func testLooksLikeChain() {
        #expect(RandomizerEngine.looksLikeChain("Chipotle Mexican Grill"))
        #expect(RandomizerEngine.looksLikeChain("CHICK-FIL-A"))
        #expect(!RandomizerEngine.looksLikeChain("Hidden Gem Ramen"))
        // Documents current behavior: substring matches anywhere count as a chain.
        #expect(RandomizerEngine.looksLikeChain("Sonic Boom Sushi"))
        #expect(RandomizerEngine.looksLikeChain("Not Quite Subway Sandwiches Co"))
    }

    // MARK: - RouteProximityEngine

    @Test("sampleCorridorPoints returns nothing for non-positive counts")
    func testSampleCorridorZeroCount() {
        let a = GeoCoordinate(latitude: 0, longitude: 0)
        let b = GeoCoordinate(latitude: 1, longitude: 1)
        #expect(RouteProximityEngine.sampleCorridorPoints(from: a, to: b, count: 0).isEmpty)
        #expect(RouteProximityEngine.sampleCorridorPoints(from: a, to: b, count: -2).isEmpty)
    }

    @Test("sampleCorridorPoints returns evenly spaced interior points")
    func testSampleCorridorPoints() {
        let a = GeoCoordinate(latitude: 0, longitude: 0)
        let b = GeoCoordinate(latitude: 4, longitude: 8)
        let points = RouteProximityEngine.sampleCorridorPoints(from: a, to: b, count: 3)
        #expect(points.count == 3)
        #expect(points[0] == GeoCoordinate(latitude: 1, longitude: 2))
        #expect(points[1] == GeoCoordinate(latitude: 2, longitude: 4))
        #expect(points[2] == GeoCoordinate(latitude: 3, longitude: 6))
    }

    @Test("Near Event mode only checks distance to the event")
    func testNearEventMode() {
        let origin = GeoCoordinate(latitude: 32.80, longitude: -97.10)
        let event = GeoCoordinate(latitude: 32.78, longitude: -96.80)
        let nearEvent = GeoCoordinate(latitude: 32.781, longitude: -96.801)
        // Directly on the route but far from the event: fine for alongTheWay, not for nearEvent.
        let midRoute = GeoCoordinate(latitude: 32.79, longitude: -96.95)

        #expect(RouteProximityEngine.isConvenient(candidate: nearEvent, origin: origin, event: event, mode: .nearEvent, maxMiles: 1.0))
        #expect(!RouteProximityEngine.isConvenient(candidate: midRoute, origin: origin, event: event, mode: .nearEvent, maxMiles: 1.0))
        #expect(RouteProximityEngine.isConvenient(candidate: midRoute, origin: origin, event: event, mode: .alongTheWay, maxMiles: 1.0))
        // Origin is ignored in nearEvent mode.
        #expect(RouteProximityEngine.isConvenient(candidate: nearEvent, origin: nil, event: event, mode: .nearEvent, maxMiles: 1.0))
    }
}
