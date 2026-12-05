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

