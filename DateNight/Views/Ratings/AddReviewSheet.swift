import SwiftUI
import SwiftData
import DateNightCore

struct AddReviewSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query private var allReviews: [FoodReview]

    let yourName: String
    let partnerName: String
    /// When set, the sheet fills in *your* side of this partner-only review instead of creating a new one.
    var editing: FoodReview? = nil

    @State private var placeName = ""
    @State private var cuisine = ""
    @State private var yourSentiment: Sentiment = .liked
    @State private var yourStars = 4
    @State private var yourDish = ""
    @State private var partnerSentiment: Sentiment = .loved
    @State private var partnerStars = 5
    @State private var partnerDish = ""

    private var trimmedName: String {
        placeName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A partner-only review (you haven't rated it) for the same place, if one exists.
    private var unratedMatch: FoodReview? {
        if let editing { return editing }
        guard !trimmedName.isEmpty else { return nil }
        let id = trimmedName.lowercased()
        return allReviews.first { !$0.youVisited && ($0.placeId == id || $0.placeName.caseInsensitiveCompare(trimmedName) == .orderedSame) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Spot") {
                    TextField("Restaurant name", text: $placeName)
                        .disabled(editing != nil)
                    TextField("Cuisine (e.g., Ramen, Tacos, Thai)", text: $cuisine)
                }

                Section("\(yourName)'s Take") {
                    Picker("Vibe", selection: $yourSentiment) {
                        ForEach(Sentiment.allCases) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                    Stepper("Rating: \(yourStars) / 5", value: $yourStars, in: 1...5)
                    TextField("What did you order? (optional)", text: $yourDish)
                }

                if editing == nil {
                Section("\(partnerName)'s Take") {
                    Picker("Vibe", selection: $partnerSentiment) {
                        ForEach(Sentiment.allCases) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                    Stepper("Rating: \(partnerStars) / 5", value: $partnerStars, in: 1...5)
                    TextField("What did they order? (optional)", text: $partnerDish)
                }
                }
            }
            .onAppear {
                if let editing, placeName.isEmpty {
                    placeName = editing.placeName
                    cuisine = editing.cuisine
                }
            }
            .navigationTitle(editing == nil ? "Log Food Spot" : "Rate Spot")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let match = unratedMatch {
                            match.yourSentiment = yourSentiment
                            match.yourStars = yourStars
                            match.yourDish = yourDish
                            let trimmedCuisine = cuisine.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmedCuisine.isEmpty && (editing != nil || match.cuisine.isEmpty) {
                                match.cuisine = trimmedCuisine
                            }
                            dismiss()
                            return
                        }
                        let review = FoodReview(
                            placeId: placeName.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
                            placeName: placeName.trimmingCharacters(in: .whitespacesAndNewlines),
                            cuisine: cuisine,
                            yourSentiment: yourSentiment,
                            yourStars: yourStars,
                            yourDish: yourDish,
                            partnerSentiment: partnerSentiment,
                            partnerStars: partnerStars,
                            partnerDish: partnerDish
                        )
                        modelContext.insert(review)
                        dismiss()
                    }
                    .disabled(placeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
