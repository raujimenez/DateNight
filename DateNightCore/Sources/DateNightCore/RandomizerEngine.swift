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

