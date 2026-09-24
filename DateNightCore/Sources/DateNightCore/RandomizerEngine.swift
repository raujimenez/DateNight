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

