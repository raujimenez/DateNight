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

    var bufferMinutes: Int = 15
    var driveToFirstMinutes: Int = 15
    var driveBetweenMinutes: Int = 10
    var isCompleted: Bool = false

    init(
        title: String = "Date Night",
        scheduledDate: Date = Date(),
        order: DateOrder = .dinnerThenEvent,
        anchor: ScheduleAnchor = .eventStart,
        isMovieDate: Bool = false,
        dinnerName: String = "",
        dinnerAddress: String = "",
        dinnerLatitude: Double = 0,
        dinnerLongitude: Double = 0,
        dinnerDurationMinutes: Int = 75,
        eventName: String = "",
        eventAddress: String = "",
        eventLatitude: Double = 0,
        eventLongitude: Double = 0,
        eventDurationMinutes: Int = 120,
        movieTitle: String = "",
        bufferMinutes: Int = 15,
        driveToFirstMinutes: Int = 15,
        driveBetweenMinutes: Int = 10
    ) {
        self.title = title
        self.scheduledDate = scheduledDate
        self.orderRaw = order.rawValue
        self.anchorRaw = anchor.rawValue
        self.isMovieDate = isMovieDate
        self.dinnerName = dinnerName
        self.dinnerAddress = dinnerAddress
        self.dinnerLatitude = dinnerLatitude
        self.dinnerLongitude = dinnerLongitude
        self.dinnerDurationMinutes = dinnerDurationMinutes
        self.eventName = eventName
        self.eventAddress = eventAddress
        self.eventLatitude = eventLatitude
        self.eventLongitude = eventLongitude
        self.eventDurationMinutes = eventDurationMinutes
        self.movieTitle = movieTitle
        self.bufferMinutes = bufferMinutes
        self.driveToFirstMinutes = driveToFirstMinutes
        self.driveBetweenMinutes = driveBetweenMinutes
    }

    var order: DateOrder {
        get { DateOrder(rawValue: orderRaw) ?? .dinnerThenEvent }
        set { orderRaw = newValue.rawValue }
    }

