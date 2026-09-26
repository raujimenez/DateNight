import Foundation

public enum Sentiment: String, Codable, CaseIterable, Sendable, Identifiable {
    case loved = "Loved It"
    case liked = "Liked It"
    case meh = "Meh"
    case skip = "Skip Next Time"

    public var id: String { rawValue }

    public var weight: Double {
        switch self {
        case .loved: return 2.5
        case .liked: return 1.4
        case .meh: return 0.6
        case .skip: return 0.0
        }
    }
}

public struct RandomizerCandidate: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let category: String
    public let isChain: Bool
    public let previouslyVisited: Bool
    public let yourSentiment: Sentiment?
    public let partnerSentiment: Sentiment?

    public init(
        id: String,
        name: String,
        category: String,
        isChain: Bool = false,
        previouslyVisited: Bool = false,
        yourSentiment: Sentiment? = nil,
        partnerSentiment: Sentiment? = nil
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.isChain = isChain
        self.previouslyVisited = previouslyVisited
        self.yourSentiment = yourSentiment
        self.partnerSentiment = partnerSentiment
    }
}

public struct RandomizerOptions: Sendable {
    public var newSpotsOnly: Bool
    public var localOnly: Bool
    public var excludeIds: Set<String>

    public init(
        newSpotsOnly: Bool = true,
        localOnly: Bool = true,
        excludeIds: Set<String> = []
    ) {
        self.newSpotsOnly = newSpotsOnly
        self.localOnly = localOnly
        self.excludeIds = excludeIds
    }
}

public enum RandomizerEngine {
    /// Common national fast-food / casual chains used to support "Local Gems Only".
    public static let commonChains: Set<String> = [
        "mcdonald's", "burger king", "wendy's", "taco bell", "subway",
        "chick-fil-a", "chipotle", "panda express", "olive garden",
        "applebee's", "chili's", "domino's", "pizza hut", "papa john's",
        "starbucks", "dunkin'", "popeyes", "kfc", "sonic", "whataburger",
        "in-n-out", "five guys", "panera bread", "buffalo wild wings"
    ]

    public static func looksLikeChain(_ name: String) -> Bool {
        let lower = name.lowercased()
        return commonChains.contains { lower.contains($0) }
    }

    /// Filters candidates according to user toggles and couple preferences (always excludes
    /// spots either partner marked as `.skip`).
    public static func eligibleCandidates(
        from all: [RandomizerCandidate],
        options: RandomizerOptions
    ) -> [RandomizerCandidate] {
        all.filter { item in
            if options.excludeIds.contains(item.id) { return false }
            if item.yourSentiment == .skip || item.partnerSentiment == .skip { return false }
            if options.newSpotsOnly && item.previouslyVisited { return false }
            if options.localOnly && item.isChain { return false }
            return true
        }
    }

    /// Computes a couple-weighted score so spots both partners love are surfaced more often
    /// when revisiting, while unvisited spots get a neutral-positive discovery weight.
    public static func coupleWeight(for candidate: RandomizerCandidate) -> Double {
        let yours = candidate.yourSentiment?.weight ?? 1.2
        let partners = candidate.partnerSentiment?.weight ?? 1.2
        if yours == 0 || partners == 0 { return 0 }
        return (yours + partners) / 2.0
    }

    /// Picks a weighted random candidate using the provided random number generator.
    public static func pickRandom<G: RandomNumberGenerator>(
        from all: [RandomizerCandidate],
        options: RandomizerOptions,
        using generator: inout G
    ) -> RandomizerCandidate? {
        let pool = eligibleCandidates(from: all, options: options)
        guard !pool.isEmpty else { return nil }

        let weights = pool.map { max(0.1, coupleWeight(for: $0)) }
        let total = weights.reduce(0, +)
        var threshold = Double.random(in: 0..<total, using: &generator)

        for (item, weight) in zip(pool, weights) {
            threshold -= weight
            if threshold <= 0 {
                return item
            }
        }
        return pool.last
    }
}
