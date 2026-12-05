import SwiftUI
import SwiftData
import DateNightCore

struct AddReviewSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let yourName: String
    let partnerName: String

    @State private var placeName = ""
    @State private var cuisine = ""
    @State private var yourSentiment: Sentiment = .liked
    @State private var yourStars = 4
    @State private var yourDish = ""
    @State private var partnerSentiment: Sentiment = .loved
    @State private var partnerStars = 5
    @State private var partnerDish = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Spot") {
                    TextField("Restaurant name", text: $placeName)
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

                Section("\(partnerName)'s Take") {
                    Picker("Vibe", selection: $partnerSentiment) {
                        ForEach(Sentiment.allCases) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                    Stepper("Rating: \(partnerStars) / 5", value: $partnerStars, in: 1...5)
                    TextField("What did she order? (optional)", text: $partnerDish)
                }
            }
            .navigationTitle("Log Food Spot")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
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
