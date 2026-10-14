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
