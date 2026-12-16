import Foundation
import DateNightCore

/// Lightweight JSON payload so you and your partner can instantly sync ratings and
/// preferences over AirDrop or iMessage — even before enabling CloudKit in a paid
/// Apple Developer account.
///
/// Format history:
/// - v1 (no `version` key): `favoriteCuisines` / `dislikes` held the sender's notes about the
///   *receiver*, so they must not be applied on import.
/// - v2: `favoriteCuisines` / `dislikes` are the sender's own preferences.
struct CoupleSyncBundle: Codable, Sendable {
    static let currentVersion = 2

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

    let version: Int
    let senderName: String
    let pairCode: String
    let exportedAt: Date
    let favoriteCuisines: String
    let dislikes: String
    let reviews: [SyncReview]

    init(
        version: Int = CoupleSyncBundle.currentVersion,
        senderName: String,
        pairCode: String,
        exportedAt: Date,
        favoriteCuisines: String,
        dislikes: String,
        reviews: [SyncReview]
    ) {
        self.version = version
        self.senderName = senderName
        self.pairCode = pairCode
        self.exportedAt = exportedAt
        self.favoriteCuisines = favoriteCuisines
        self.dislikes = dislikes
        self.reviews = reviews
    }

    // Tolerant decoding so bundles exported by older app versions still import.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        senderName = try c.decodeIfPresent(String.self, forKey: .senderName) ?? "Partner"
        pairCode = try c.decodeIfPresent(String.self, forKey: .pairCode) ?? ""
        exportedAt = try c.decodeIfPresent(Date.self, forKey: .exportedAt) ?? Date()
        favoriteCuisines = try c.decodeIfPresent(String.self, forKey: .favoriteCuisines) ?? ""
        dislikes = try c.decodeIfPresent(String.self, forKey: .dislikes) ?? ""
        reviews = try c.decode([SyncReview].self, forKey: .reviews)
    }
}

enum CoupleSyncService {
    static func exportJSON(profile: CoupleProfile, reviews: [FoodReview]) -> String {
        let bundle = CoupleSyncBundle(
            senderName: profile.yourName,
            pairCode: profile.pairCode,
            exportedAt: Date(),
            favoriteCuisines: profile.yourFavoriteCuisines,
            dislikes: profile.yourDislikes,
            reviews: reviews.compactMap { r in
                // Only share ratings you actually made; partner-only imports have no sender rating.
                guard let sentiment = r.yourSentiment, let stars = r.yourStars else { return nil }
                return CoupleSyncBundle.SyncReview(
                    placeId: r.placeId,
                    placeName: r.placeName,
                    cuisine: r.cuisine,
                    address: r.address,
                    visitedAt: r.visitedAt,
                    senderSentiment: sentiment,
                    senderStars: stars,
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

    enum PairCodeCheck: Equatable {
        case firstPairing   // no partner code stored yet; adopt the bundle's code
        case match
        case missingCode    // bundle has no pair code
        case ownCode        // bundle came from this device's own profile
        case mismatch(expected: String, received: String)
    }

    static func checkPairCode(bundle: CoupleSyncBundle, ownCode: String, storedPartnerCode: String) -> PairCodeCheck {
        let stored = storedPartnerCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let received = bundle.pairCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let own = ownCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if received.isEmpty { return .missingCode }
        if received == own { return .ownCode }
        if stored.isEmpty { return .firstPairing }
        return stored == received ? .match : .mismatch(expected: stored, received: received)
    }

    /// Finds the local review an incoming one refers to. Matches on `placeId` first; otherwise
    /// on name + address (case-insensitive) so different branches of the same chain stay separate.
    static func matchingReview(for incoming: CoupleSyncBundle.SyncReview, in reviews: [FoodReview]) -> FoodReview? {
        if !incoming.placeId.isEmpty, let hit = reviews.first(where: { $0.placeId == incoming.placeId }) {
            return hit
        }
        func norm(_ s: String) -> String {
            s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        let name = norm(incoming.placeName)
        let address = norm(incoming.address)
        return reviews.first { r in
            guard norm(r.placeName) == name else { return false }
            // Different non-empty place IDs are different places even if name/address agree.
            if !r.placeId.isEmpty, !incoming.placeId.isEmpty, r.placeId != incoming.placeId { return false }
            let other = norm(r.address)
            // Two different non-empty addresses mean different branches.
            return address.isEmpty || other.isEmpty || address == other
        }
    }
}
