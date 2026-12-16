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
    @State private var reviewToRate: FoodReview?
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
                    }
                }
            }
            .sheet(isPresented: $showAddSheet) {
                AddReviewSheet(yourName: yourName, partnerName: partnerName)
            }
            .sheet(item: $reviewToRate) { review in
                AddReviewSheet(yourName: yourName, partnerName: partnerName, editing: review)
            }
        }
    }

    @ViewBuilder
    private var foodLogContent: some View {
        if filteredReviews.isEmpty {
            VStack(spacing: 16) {
                Spacer()
                IconMedallion(systemName: "fork.knife", colors: [.orange, DateNightTheme.rose], size: 60)
                Text("No Food Spots Logged Yet")
                    .font(.title3.bold())
                Text("Log what you both ordered and whether they loved it so Spin & Randomizer pick even better spots.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Button {
                    showAddSheet = true
                } label: {
                    Label("Log First Spot", systemImage: "plus")
                        .font(.headline)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(DateNightTheme.rose)
                Spacer()
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(filteredReviews) { review in
                        GlassCard {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(review.placeName)
                                            .font(.headline.bold())
                                        HStack(spacing: 6) {
                                            if !review.cuisine.isEmpty {
                                                Text(review.cuisine)
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal, 8)
                                                    .padding(.vertical, 3)
                                                    .background(Color.orange.opacity(0.16), in: Capsule())
                                                    .foregroundStyle(.orange)
                                            }
                                            Text(review.visitedAt.formatted(date: .abbreviated, time: .omitted))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Button(role: .destructive) {
                                        modelContext.delete(review)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                HStack(spacing: 10) {
                                    ratingCard(
                                        name: yourName,
                                        sentiment: review.yourSentiment,
                                        stars: review.yourStars,
                                        dish: review.yourDish,
                                        tint: DateNightTheme.indigo
                                    )
                                    ratingCard(
                                        name: partnerName,
                                        sentiment: review.partnerSentiment,
                                        stars: review.partnerStars,
                                        dish: review.partnerDish,
                                        tint: DateNightTheme.rose
                                    )
                                }

                                if !review.youVisited {
                                    Button {
                                        reviewToRate = review
                                    } label: {
                                        Label("Add your rating", systemImage: "star.bubble")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(DateNightTheme.indigo)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 24)
            }
            .searchable(text: $filterText, prompt: "Search spots or dishes...")
        }
    }

    private func ratingCard(name: String, sentiment: Sentiment?, stars: Int?, dish: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(name)
                    .font(.caption.bold())
                    .foregroundStyle(tint)
                Spacer()
                if let stars {
                    Text(String(repeating: "★", count: stars))
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
            Text(sentiment?.rawValue ?? "Not rated yet")
                .font(.caption.weight(.semibold))
                .foregroundStyle(sentiment == nil ? .secondary : .primary)
            if !dish.isEmpty {
                Text("“\(dish)”")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
