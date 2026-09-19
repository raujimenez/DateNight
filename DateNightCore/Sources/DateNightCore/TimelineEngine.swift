import Foundation

/// Order of stops for a date night.
public enum DateOrder: String, Codable, CaseIterable, Sendable, Identifiable {
    case dinnerThenEvent = "Dinner → Event"
    case eventThenDinner = "Event → Dinner"

    public var id: String { rawValue }
}

/// Which timestamp anchors the auto-calculated schedule.
public enum ScheduleAnchor: String, Codable, CaseIterable, Sendable, Identifiable {
    case eventStart = "Event / Showtime"
    case departure = "Leave Home At"

    public var id: String { rawValue }
}

/// Input parameters for computing a date timeline.
public struct TimelineInput: Sendable {
    public var order: DateOrder
    public var anchor: ScheduleAnchor
    public var anchorTime: Date
    public var dinnerDurationMinutes: Int
    public var eventDurationMinutes: Int
    public var bufferMinutes: Int
    public var driveToFirstStopMinutes: Int
    public var driveBetweenStopsMinutes: Int
    public var dinnerName: String
    public var eventName: String

