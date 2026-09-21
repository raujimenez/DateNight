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

    public init(
        order: DateOrder,
        anchor: ScheduleAnchor,
        anchorTime: Date,
        dinnerDurationMinutes: Int = 75,
        eventDurationMinutes: Int = 120,
        bufferMinutes: Int = 15,
        driveToFirstStopMinutes: Int = 15,
        driveBetweenStopsMinutes: Int = 10,
        dinnerName: String = "Dinner",
        eventName: String = "Event"
    ) {
        self.order = order
        self.anchor = anchor
        self.anchorTime = anchorTime
        self.dinnerDurationMinutes = max(15, dinnerDurationMinutes)
        self.eventDurationMinutes = max(15, eventDurationMinutes)
        self.bufferMinutes = max(0, bufferMinutes)
        self.driveToFirstStopMinutes = max(0, driveToFirstStopMinutes)
        self.driveBetweenStopsMinutes = max(0, driveBetweenStopsMinutes)
        self.dinnerName = dinnerName
        self.eventName = eventName
    }
}

public enum TimelineStepKind: String, Codable, Sendable {
    case depart
    case drive
    case dinner
    case buffer
    case event
}

public struct TimelineStep: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let kind: TimelineStepKind
    public let title: String
    public let subtitle: String
    public let startTime: Date
    public let endTime: Date

    public var durationMinutes: Int {
        Int(round(endTime.timeIntervalSince(startTime) / 60.0))
    }

    public init(
        id: UUID = UUID(),
        kind: TimelineStepKind,
        title: String,
        subtitle: String,
        startTime: Date,
        endTime: Date
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.startTime = startTime
        self.endTime = endTime
    }
}

public struct ComputedTimeline: Equatable, Sendable {
    public let leaveHomeAt: Date
    public let finishAt: Date
    public let steps: [TimelineStep]
    public let warning: String?

    public init(leaveHomeAt: Date, finishAt: Date, steps: [TimelineStep], warning: String?) {
        self.leaveHomeAt = leaveHomeAt
        self.finishAt = finishAt
        self.steps = steps
        self.warning = warning
    }
}

public enum TimelineEngine {
    /// Computes an ordered date-night schedule, working either backward from an event/showtime
    /// or forward from a departure time.
    public static func compute(_ input: TimelineInput, now: Date = Date()) -> ComputedTimeline {
        func add(_ minutes: Int, to date: Date) -> Date {
            date.addingTimeInterval(TimeInterval(minutes * 60))
        }

        var steps: [TimelineStep] = []
        let leaveAt: Date

        switch (input.order, input.anchor) {
        case (.dinnerThenEvent, .eventStart):
            // Work backward from event start time
            let eventStart = input.anchorTime
            let eventEnd = add(input.eventDurationMinutes, to: eventStart)
            let arriveAtEvent = add(-input.bufferMinutes, to: eventStart)
            let leaveDinner = add(-input.driveBetweenStopsMinutes, to: arriveAtEvent)
            let dinnerStart = add(-input.dinnerDurationMinutes, to: leaveDinner)
            leaveAt = add(-input.driveToFirstStopMinutes, to: dinnerStart)

            steps = [
                TimelineStep(
                    kind: .depart,
                    title: "Leave for \(input.dinnerName)",
                    subtitle: "\(input.driveToFirstStopMinutes) min drive",
                    startTime: leaveAt,
                    endTime: dinnerStart
                ),
                TimelineStep(
                    kind: .dinner,
                    title: input.dinnerName,
                    subtitle: "\(input.dinnerDurationMinutes) min meal",
                    startTime: dinnerStart,
                    endTime: leaveDinner
                ),
                TimelineStep(
                    kind: .drive,
                    title: "Head to \(input.eventName)",
                    subtitle: "\(input.driveBetweenStopsMinutes) min drive + \(input.bufferMinutes) min parking buffer",
                    startTime: leaveDinner,
                    endTime: eventStart
                ),
                TimelineStep(
                    kind: .event,
                    title: input.eventName,
                    subtitle: "\(input.eventDurationMinutes) min",
                    startTime: eventStart,
                    endTime: eventEnd
                )
            ]

        case (.dinnerThenEvent, .departure):
            // Work forward from leave-home time
            leaveAt = input.anchorTime
            let dinnerStart = add(input.driveToFirstStopMinutes, to: leaveAt)
            let dinnerEnd = add(input.dinnerDurationMinutes, to: dinnerStart)
            let eventStart = add(input.driveBetweenStopsMinutes + input.bufferMinutes, to: dinnerEnd)
            let eventEnd = add(input.eventDurationMinutes, to: eventStart)

            steps = [
                TimelineStep(
                    kind: .depart,
                    title: "Leave for \(input.dinnerName)",
                    subtitle: "\(input.driveToFirstStopMinutes) min drive",
                    startTime: leaveAt,
                    endTime: dinnerStart
                ),
                TimelineStep(
                    kind: .dinner,
                    title: input.dinnerName,
                    subtitle: "\(input.dinnerDurationMinutes) min meal",
                    startTime: dinnerStart,
                    endTime: dinnerEnd
                ),
                TimelineStep(
                    kind: .drive,
                    title: "Head to \(input.eventName)",
                    subtitle: "\(input.driveBetweenStopsMinutes) min drive + \(input.bufferMinutes) min parking buffer",
                    startTime: dinnerEnd,
                    endTime: eventStart
                ),
                TimelineStep(
                    kind: .event,
                    title: input.eventName,
                    subtitle: "\(input.eventDurationMinutes) min",
                    startTime: eventStart,
                    endTime: eventEnd
                )
            ]

        case (.eventThenDinner, .eventStart):
            // Anchor on event start; dinner happens after
            let eventStart = input.anchorTime
            let arriveAtEvent = add(-input.bufferMinutes, to: eventStart)
            leaveAt = add(-input.driveToFirstStopMinutes, to: arriveAtEvent)
            let eventEnd = add(input.eventDurationMinutes, to: eventStart)
            let dinnerStart = add(input.driveBetweenStopsMinutes, to: eventEnd)
            let dinnerEnd = add(input.dinnerDurationMinutes, to: dinnerStart)

            steps = [
                TimelineStep(
                    kind: .depart,
                    title: "Leave for \(input.eventName)",
                    subtitle: "\(input.driveToFirstStopMinutes) min drive + \(input.bufferMinutes) min parking buffer",
                    startTime: leaveAt,
                    endTime: eventStart
                ),
                TimelineStep(
                    kind: .event,
                    title: input.eventName,
                    subtitle: "\(input.eventDurationMinutes) min",
                    startTime: eventStart,
                    endTime: eventEnd
                ),
                TimelineStep(
                    kind: .drive,
                    title: "Head to \(input.dinnerName)",
                    subtitle: "\(input.driveBetweenStopsMinutes) min drive",
                    startTime: eventEnd,
                    endTime: dinnerStart
                ),
                TimelineStep(
                    kind: .dinner,
                    title: input.dinnerName,
                    subtitle: "\(input.dinnerDurationMinutes) min meal",
                    startTime: dinnerStart,
                    endTime: dinnerEnd
                )
            ]

        case (.eventThenDinner, .departure):
            leaveAt = input.anchorTime
            let eventStart = add(input.driveToFirstStopMinutes + input.bufferMinutes, to: leaveAt)
            let eventEnd = add(input.eventDurationMinutes, to: eventStart)
            let dinnerStart = add(input.driveBetweenStopsMinutes, to: eventEnd)
            let dinnerEnd = add(input.dinnerDurationMinutes, to: dinnerStart)

            steps = [
                TimelineStep(
                    kind: .depart,
                    title: "Leave for \(input.eventName)",
                    subtitle: "\(input.driveToFirstStopMinutes) min drive + \(input.bufferMinutes) min parking buffer",
                    startTime: leaveAt,
                    endTime: eventStart
                ),
                TimelineStep(
                    kind: .event,
                    title: input.eventName,
                    subtitle: "\(input.eventDurationMinutes) min",
                    startTime: eventStart,
                    endTime: eventEnd
                ),
                TimelineStep(
                    kind: .drive,
                    title: "Head to \(input.dinnerName)",
                    subtitle: "\(input.driveBetweenStopsMinutes) min drive",
                    startTime: eventEnd,
                    endTime: dinnerStart
                ),
                TimelineStep(
                    kind: .dinner,
                    title: input.dinnerName,
                    subtitle: "\(input.dinnerDurationMinutes) min meal",
                    startTime: dinnerStart,
                    endTime: dinnerEnd
                )
            ]
        }

        var warning: String?
        if leaveAt < now.addingTimeInterval(-60) {
            warning = "Tight schedule: you'd need to have already left! Try a quicker dinner or a later showtime."
        } else if input.bufferMinutes < 10 {
            warning = "Less than 10 minutes of parking buffer—consider adding a bit more cushion."
        }

        let finishAt = steps.last?.endTime ?? leaveAt
        return ComputedTimeline(leaveHomeAt: leaveAt, finishAt: finishAt, steps: steps, warning: warning)
    }
}
