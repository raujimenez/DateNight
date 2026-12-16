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

    var anchor: ScheduleAnchor {
        get { ScheduleAnchor(rawValue: anchorRaw) ?? .eventStart }
        set { anchorRaw = newValue.rawValue }
    }
}

/// Post-date food & restaurant rating logged locally in SwiftData, with separate fields
/// for both partners so you can see what each of you liked/disliked and what you ordered.
///
/// `yourSentimentRaw` / `yourStars` (and the partner equivalents) are `nil` when you have not rated or visited the place
/// (for example a review that only exists because your partner shared it).
@Model
final class FoodReview {
    var id: UUID = UUID()
    var placeId: String = ""
    var placeName: String = ""
    var cuisine: String = ""
    var address: String = ""
    var visitedAt: Date = Date()

    // Your rating & dish
    var yourSentimentRaw: String? = Sentiment.liked.rawValue
    var yourStars: Int? = 4
    var yourDish: String = ""
    var yourNotes: String = ""

    // Partner's rating & dish
    var partnerSentimentRaw: String? = Sentiment.liked.rawValue
    var partnerStars: Int? = 4
    var partnerDish: String = ""
    var partnerNotes: String = ""

    init(
        placeId: String,
        placeName: String,
        cuisine: String = "",
        address: String = "",
        visitedAt: Date = Date(),
        yourSentiment: Sentiment? = .liked,
        yourStars: Int? = 4,
        yourDish: String = "",
        yourNotes: String = "",
        partnerSentiment: Sentiment? = .liked,
        partnerStars: Int? = 4,
        partnerDish: String = "",
        partnerNotes: String = ""
    ) {
        self.placeId = placeId
        self.placeName = placeName
        self.cuisine = cuisine
        self.address = address
        self.visitedAt = visitedAt
        self.yourSentimentRaw = yourSentiment?.rawValue
        self.yourStars = yourStars
        self.yourDish = yourDish
        self.yourNotes = yourNotes
        self.partnerSentimentRaw = partnerSentiment?.rawValue
        self.partnerStars = partnerStars
        self.partnerDish = partnerDish
        self.partnerNotes = partnerNotes
    }

    /// `nil` when you haven't rated / visited this place yet.
    var yourSentiment: Sentiment? {
        get { yourSentimentRaw.flatMap { Sentiment(rawValue: $0) } }
        set { yourSentimentRaw = newValue?.rawValue }
    }

    /// True when you have your own rating for this place (as opposed to a partner-only import).
    var youVisited: Bool { yourSentimentRaw != nil }

    /// `nil` when your partner hasn't rated this place yet.
    var partnerSentiment: Sentiment? {
        get { partnerSentimentRaw.flatMap { Sentiment(rawValue: $0) } }
        set { partnerSentimentRaw = newValue?.rawValue }
    }

    /// True when your partner has their own rating for this place.
    var partnerVisited: Bool { partnerSentimentRaw != nil }
}

/// Shared couple profile storing names, dining preferences, and AMC A-List defaults.
@Model
final class CoupleProfile {
    var id: UUID = UUID()
    var yourName: String = "You"
    var partnerName: String = "Partner"
    var partnerFavoriteCuisines: String = "Tacos, Ramen, Italian"
    var partnerDislikes: String = ""
    /// Your own dining preferences, shared with your partner via sync export.
    var yourFavoriteCuisines: String = ""
    var yourDislikes: String = ""
    /// Pair code of the partner's device, learned from the first import (empty until paired).
    var partnerPairCode: String = ""
    var defaultMaxDetourMiles: Double = 3.5
    var defaultDinnerMinutes: Int = 75
    var defaultMovieDinnerMinutes: Int = 50
    var defaultBufferMinutes: Int = 15
    var pairCode: String = String(UUID().uuidString.prefix(6)).uppercased()

    init(
        yourName: String = "You",
        partnerName: String = "Partner"
    ) {
        self.yourName = yourName
        self.partnerName = partnerName
    }

    // Optional home / start address used when device location is unavailable.
    var homeAddress: String = ""
    var homeLatitude: Double = 0
    var homeLongitude: Double = 0
    var hasHomeCoordinate: Bool = false
}

/// Favorite nearby AMC theater saved for one-tap Movie & Food dates.
@Model
final class FavoriteTheater {
    var id: UUID = UUID()
    var name: String = ""
    var address: String = ""
    var latitude: Double = 0
    var longitude: Double = 0
    var isDefault: Bool = false

    init(name: String, address: String, latitude: Double, longitude: Double, isDefault: Bool = false) {
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.isDefault = isDefault
    }
}
