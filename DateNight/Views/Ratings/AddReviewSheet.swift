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
