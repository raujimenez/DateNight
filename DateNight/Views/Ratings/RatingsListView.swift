import SwiftUI
import SwiftData
import DateNightCore

enum FoodUsSegment: String, CaseIterable, Identifiable {
    case foodLog = "Food Log"
    case couple = "Couple & Sync"

    var id: String { rawValue }
}

struct RatingsListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \FoodReview.visitedAt, order: .reverse) private var reviews: [FoodReview]
    @Query private var profiles: [CoupleProfile]

    @State private var segment: FoodUsSegment = .foodLog
    @State private var showAddSheet = false
    @State private var filterText = ""

    private var yourName: String { profiles.first?.yourName ?? "You" }
    private var partnerName: String { profiles.first?.partnerName ?? "Partner" }

    private var filteredReviews: [FoodReview] {
        guard !filterText.isEmpty else { return reviews }
        return reviews.filter {
            $0.placeName.localizedCaseInsensitiveContains(filterText) ||
            $0.yourDish.localizedCaseInsensitiveContains(filterText) ||
            $0.partnerDish.localizedCaseInsensitiveContains(filterText) ||
            $0.cuisine.localizedCaseInsensitiveContains(filterText)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DateNightBackdrop(accent: segment == .foodLog ? .orange : DateNightTheme.indigo)

                VStack(spacing: 0) {
                    Picker("Section", selection: $segment) {
                        ForEach(FoodUsSegment.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)

                    if segment == .couple {
                        CoupleProfileView()
                    } else {
                        foodLogContent
                    }
                }
            }
            .navigationTitle(segment == .foodLog ? "Food Log" : "Couple & Sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if segment == .foodLog {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            showAddSheet = true
                        } label: {
                            Label("Log Spot", systemImage: "plus.circle.fill")
                        }
