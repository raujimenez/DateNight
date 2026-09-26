import Foundation
import SwiftData
import DateNightCore

/// A planned or completed date night stored in SwiftData (CloudKit-ready).
@Model
final class DatePlan {
    var id: UUID = UUID()
    var title: String = "Date Night"
    var createdAt: Date = Date()
    var scheduledDate: Date = Date()
    var orderRaw: String = DateOrder.dinnerThenEvent.rawValue
    var anchorRaw: String = ScheduleAnchor.eventStart.rawValue
    var isMovieDate: Bool = false

    // Dining Stop
    var dinnerName: String = ""
    var dinnerAddress: String = ""
    var dinnerLatitude: Double = 0
    var dinnerLongitude: Double = 0
    var dinnerDurationMinutes: Int = 75

    // Event / Movie Stop
    var eventName: String = ""
    var eventAddress: String = ""
    var eventLatitude: Double = 0
    var eventLongitude: Double = 0
    var eventDurationMinutes: Int = 120
    var movieTitle: String = ""

