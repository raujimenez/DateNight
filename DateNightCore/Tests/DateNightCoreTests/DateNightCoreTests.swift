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

