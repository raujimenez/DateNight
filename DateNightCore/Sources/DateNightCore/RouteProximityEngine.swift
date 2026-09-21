import Foundation

public struct GeoCoordinate: Codable, Equatable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

public enum DiningProximityMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case nearEvent = "Near Event"
    case alongTheWay = "Along the Way"

    public var id: String { rawValue }
}

