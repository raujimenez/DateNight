import SwiftUI
import SwiftData
import MapKit
import SafariServices
import UIKit
import DateNightCore

enum MovieStep: Int, CaseIterable, Identifiable {
    case movie = 0
    case food = 1
    case schedule = 2

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .movie: return "Movie"
        case .food: return "Food"
        case .schedule: return "Timeline"
        }
    }

    var headline: String {
        switch self {
        case .movie: return "Pick a theater & showtime"
        case .food: return "Grab a quick local bite?"
        case .schedule: return "Movie night is locked in."
        }
    }
}

