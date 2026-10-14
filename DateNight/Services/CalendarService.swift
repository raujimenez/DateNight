import Foundation
import EventKit
import DateNightCore

@MainActor
final class CalendarService {
    private let store = EKEventStore()

    func addDateToCalendar(title: String, timeline: ComputedTimeline, location: String) async throws {
        let granted = try await store.requestWriteOnlyAccessToEvents()
        guard granted else {
            throw NSError(domain: "DateNight.Calendar", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Calendar permission was not granted."
            ])
        }

        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = timeline.leaveHomeAt
        event.endDate = timeline.finishAt
        event.location = location
        event.notes = timeline.steps.map { step in
            let time = step.startTime.formatted(date: .omitted, time: .shortened)
            return "• \(time) — \(step.title) (\(step.subtitle))"
        }.joined(separator: "\n")
        event.calendar = store.defaultCalendarForNewEvents

        try store.save(event, span: .thisEvent)
    }
}
