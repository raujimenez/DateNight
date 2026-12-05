import SwiftUI
import SwiftData
import DateNightCore

struct CoupleProfileView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var profiles: [CoupleProfile]
    @Query private var reviews: [FoodReview]
    @AppStorage("appearanceMode") private var appearanceModeRaw: String = AppearanceMode.system.rawValue
    @AppStorage("googlePlacesAPIKey") private var googlePlacesAPIKey: String = ""
    @AppStorage("serpAPIKey") private var serpAPIKey: String = ""

    @State private var importJSONText = ""
    @State private var showImportSheet = false
    @State private var showAdvancedSettings = false
    @State private var syncStatusMessage: String?

    private var profile: CoupleProfile? {
        profiles.first
    }

    private var partnerLovedSpots: [FoodReview] {
        reviews.filter { $0.partnerSentiment == .loved }
    }

    private var partnerSkippedSpots: [FoodReview] {
        reviews.filter { $0.partnerSentiment == .skip }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                coupleBannerCard
                appearanceCard
                insightsCard
                syncCard
                advancedSettingsCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 28)
        }
        .onAppear {
            if profiles.isEmpty {
                modelContext.insert(CoupleProfile())
            }
        }
        .sheet(isPresented: $showImportSheet) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Paste the DateNight sync JSON from \(profile?.partnerName ?? "Partner") below:")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $importJSONText)
                        .font(.caption.monospaced())
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.3)))
                }
                .padding()
                .navigationTitle("Import Partner Ratings")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showImportSheet = false }
                    }
