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
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(bundle),
              let string = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return string
    }

    static func decodeBundle(from json: String) throws -> CoupleSyncBundle {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = json.data(using: .utf8) else {
            throw NSError(domain: "CoupleSync", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Invalid text encoding."
            ])
        }
        return try decoder.decode(CoupleSyncBundle.self, from: data)
    }
}
