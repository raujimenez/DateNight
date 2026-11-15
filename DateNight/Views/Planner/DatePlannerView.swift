import SwiftUI
import SwiftData
import MapKit
import SafariServices
import UIKit
import DateNightCore

enum NightMode: String, CaseIterable, Identifiable {
    case dateNight = "Date Night"
    case amcMovie = "AMC Movie"

    var id: String { rawValue }
}

private struct PlannerSafariSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

struct DatePlannerView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var scheme
    @Environment(LocationManager.self) private var locationManager
    @Query private var reviews: [FoodReview]
    @Query private var profiles: [CoupleProfile]
    @Query private var favoriteTheaters: [FavoriteTheater]
    @Query(sort: \DatePlan.scheduledDate, order: .reverse) private var savedPlans: [DatePlan]

