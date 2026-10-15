import Foundation
import DateNightCore

/// Lightweight JSON payload so Raul & his girlfriend can instantly sync ratings and
/// preferences over AirDrop or iMessage — even before enabling CloudKit in a paid
/// Apple Developer account.
struct CoupleSyncBundle: Codable, Sendable {
    struct SyncReview: Codable, Sendable {
        let placeId: String
        let placeName: String
        let cuisine: String
        let address: String
        let visitedAt: Date
        let senderSentiment: Sentiment
        let senderStars: Int
        let senderDish: String
        let senderNotes: String
    }

    let senderName: String
    let pairCode: String
    let exportedAt: Date
    let favoriteCuisines: String
    let dislikes: String
    let reviews: [SyncReview]
}

enum CoupleSyncService {
    static func exportJSON(profile: CoupleProfile, reviews: [FoodReview]) -> String {
        let bundle = CoupleSyncBundle(
            senderName: profile.yourName,
            pairCode: profile.pairCode,
            exportedAt: Date(),
            favoriteCuisines: profile.partnerFavoriteCuisines,
            dislikes: profile.partnerDislikes,
            reviews: reviews.map { r in
                CoupleSyncBundle.SyncReview(
                    placeId: r.placeId,
                    placeName: r.placeName,
                    cuisine: r.cuisine,
                    address: r.address,
                    visitedAt: r.visitedAt,
                    senderSentiment: r.yourSentiment,
                    senderStars: r.yourStars,
                    senderDish: r.yourDish,
                    senderNotes: r.yourNotes
                )
            }
