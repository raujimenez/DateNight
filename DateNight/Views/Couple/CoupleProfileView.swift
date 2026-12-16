import SwiftUI
import SwiftData
import CoreLocation
import DateNightCore

struct CoupleProfileView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var profiles: [CoupleProfile]
    @Query private var reviews: [FoodReview]
    @AppStorage("appearanceMode") private var appearanceModeRaw: String = AppearanceMode.system.rawValue
    @Environment(APIKeySettings.self) private var apiKeys

    @State private var importJSONText = ""
    @State private var showImportSheet = false
    @State private var showAdvancedSettings = false
    @State private var syncStatusMessage: String?
    @State private var pendingBundle: CoupleSyncBundle?
    @State private var homeAddressInput = ""
    @State private var homeStatus: String?
    @State private var isGeocodingHome = false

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
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Merge") {
                            showImportSheet = false
                            prepareImport()
                        }
                        .disabled(importJSONText.isEmpty)
                    }
                }
            }
        }
        .alert("Import Ratings?", isPresented: Binding(
            get: { pendingBundle != nil },
            set: { if !$0 { pendingBundle = nil } }
        )) {
            Button("Import") {
                if let bundle = pendingBundle { mergePartnerBundle(bundle) }
                pendingBundle = nil
            }
            Button("Cancel", role: .cancel) { pendingBundle = nil }
        } message: {
            if let bundle = pendingBundle {
                Text("Import \(bundle.reviews.count) ratings from \(bundle.senderName)?")
            }
        }
        .alert("Couple Sync", isPresented: Binding(
            get: { syncStatusMessage != nil },
            set: { if !$0 { syncStatusMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(syncStatusMessage ?? "")
        }
    }

    private var coupleBannerCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(.white.opacity(0.18))
                    .frame(width: 48, height: 48)
                Image(systemName: "heart.fill")
                    .font(.title3)
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("\(profile?.yourName ?? "You") & \(profile?.partnerName ?? "Partner")")
                    .font(.system(.title3, design: .serif).bold())
                Text("Pair Code · \(profile?.pairCode ?? "------")")
                    .font(.caption.monospaced().weight(.medium))
                    .opacity(0.88)
            }
            Spacer()
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(DateNightTheme.rose, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Appearance")

            GlassCard {
                Picker("Theme", selection: $appearanceModeRaw) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Label(mode.rawValue, systemImage: mode.icon)
                            .tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    private var advancedSettingsCard: some View {
        GlassCard {
            DisclosureGroup("Profile Preferences & Google Places Key", isExpanded: $showAdvancedSettings) {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Your Name", text: Binding(
                        get: { profile?.yourName ?? "" },
                        set: { profile?.yourName = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)

                    TextField("Partner's Name", text: Binding(
                        get: { profile?.partnerName ?? "" },
                        set: { profile?.partnerName = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)

                    TextField("Your favorite cuisines (shared with your partner)", text: Binding(
                        get: { profile?.yourFavoriteCuisines ?? "" },
                        set: { profile?.yourFavoriteCuisines = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)

                    TextField("Your dislikes (shared with your partner)", text: Binding(
                        get: { profile?.yourDislikes ?? "" },
                        set: { profile?.yourDislikes = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)

                    TextField("Partner pair code (set on first import)", text: Binding(
                        get: { profile?.partnerPairCode ?? "" },
                        set: { profile?.partnerPairCode = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()

                    TextField("Partner's favorite cuisines", text: Binding(
                        get: { profile?.partnerFavoriteCuisines ?? "" },
                        set: { profile?.partnerFavoriteCuisines = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)

                    TextField("Dislikes / Avoid", text: Binding(
                        get: { profile?.partnerDislikes ?? "" },
                        set: { profile?.partnerDislikes = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)

                    Divider()

                    homeAddressSection

                    Divider()

                    APIKeyField(title: "Google Places API Key (optional)", keyPath: \.googlePlacesAPIKey, apiKeys: apiKeys)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Text("Apple Maps doesn't share public star ratings with apps. Paste a free Google Places API (New) key here to light up live 5-star ratings, review counts, and photos on all events & restaurants.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if let consoleURL = URL(string: "https://console.cloud.google.com/apis/library/places-backend.googleapis.com") {
                        Link(destination: consoleURL) {
                            Label("Enable Places API (New) in Google Cloud", systemImage: "safari")
                                .font(.caption.weight(.semibold))
                        }
                    }

                    Divider()

                    APIKeyField(title: "SerpApi Key (optional — Live AMC Showtimes)", keyPath: \.serpAPIKey, apiKeys: apiKeys)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Text("Optional: automatically loads tappable live movie titles & showtime pills for your selected AMC theater right inside the AMC tab.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 10)
            }
            .font(.subheadline.weight(.semibold))
            .tint(DateNightTheme.rose)
        }
    }

    private var homeAddressSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Home / start address (optional)", text: $homeAddressInput)
                .textFieldStyle(.roundedBorder)
                .textContentType(.fullStreetAddress)
                .onAppear {
                    if homeAddressInput.isEmpty { homeAddressInput = profile?.homeAddress ?? "" }
                }

            HStack {
                Button(isGeocodingHome ? "Looking up…" : "Save Address") {
                    Task { await saveHomeAddress() }
                }
                .disabled(isGeocodingHome || homeAddressInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if profile?.hasHomeCoordinate == true {
                    Button("Clear", role: .destructive) { clearHomeAddress() }
                }
            }
            .font(.caption.weight(.semibold))

            Text(homeStatus ?? "Used as your drive-time start when location is off or unavailable (otherwise Dallas is used).")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func saveHomeAddress() async {
        let query = homeAddressInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let profile, !query.isEmpty else { return }
        isGeocodingHome = true
        defer { isGeocodingHome = false }
        do {
            let marks = try await CLGeocoder().geocodeAddressString(query)
            guard let loc = marks.first?.location else {
                homeStatus = "Couldn't find that address."
                return
            }
            profile.homeAddress = query
            profile.homeLatitude = loc.coordinate.latitude
            profile.homeLongitude = loc.coordinate.longitude
            profile.hasHomeCoordinate = true
            homeStatus = "Saved. Drive times will start here when location is unavailable."
        } catch {
            homeStatus = "Couldn't look up that address. Check it and try again."
        }
    }

    private func clearHomeAddress() {
        guard let profile else { return }
        profile.homeAddress = ""
        profile.homeLatitude = 0
        profile.homeLongitude = 0
        profile.hasHomeCoordinate = false
        homeAddressInput = ""
        homeStatus = "Home address cleared."
    }

    private var insightsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "\(profile?.partnerName ?? "Partner")'s Taste Profile")

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        statBadge(value: "\(partnerLovedSpots.count)", label: "Spots Loved", color: DateNightTheme.rose)
                        statBadge(value: "\(partnerSkippedSpots.count)", label: "Auto-Skipped", color: .orange)
                        statBadge(value: "\(reviews.count)", label: "Total Logged", color: DateNightTheme.indigo)
                    }

                    if !partnerLovedSpots.isEmpty {
                        Divider()
                        ForEach(partnerLovedSpots.prefix(3)) { spot in
                            HStack {
                                Image(systemName: "heart.fill")
                                    .font(.caption)
                                    .foregroundStyle(DateNightTheme.rose)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(spot.placeName).font(.subheadline.weight(.semibold))
                                    if !spot.partnerDish.isEmpty {
                                        Text("Loved: \(spot.partnerDish)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                        }
                    }
                }
            }
        }
    }

    private var syncCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Pair & Sync Ratings")

            GlassCard {
                VStack(spacing: 12) {
                    if let activeProfile = profile {
                        ShareLink(
                            item: CoupleSyncService.exportJSON(profile: activeProfile, reviews: reviews),
                            subject: Text("DateNight Sync from \(activeProfile.yourName)")
                        ) {
                            Label("Send Ratings to \(activeProfile.partnerName)", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .foregroundStyle(.white)
                                .background(DateNightTheme.coupleGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }

                    Button { showImportSheet = true } label: {
                        Label("Import \(profile?.partnerName ?? "Partner")'s Ratings", systemImage: "square.and.arrow.down")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)

                    Text("Free AirDrop / iMessage sync works out of the box. Enable iCloud + CloudKit in Xcode Signing & Capabilities anytime for automatic background sync.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func statBadge(value: String, label: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title2.bold().monospacedDigit())
                .foregroundStyle(color)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// Decodes and validates the pasted JSON, then asks for confirmation before merging.
    private func prepareImport() {
        do {
            let bundle = try CoupleSyncService.decodeBundle(from: importJSONText)
            guard let activeProfile = profile else {
                syncStatusMessage = "No couple profile found. Please try again."
                return
            }
            switch CoupleSyncService.checkPairCode(
                bundle: bundle,
                ownCode: activeProfile.pairCode,
                storedPartnerCode: activeProfile.partnerPairCode
            ) {
            case .firstPairing, .match:
                pendingBundle = bundle
            case .missingCode:
                syncStatusMessage = "This sync data has no pair code, so it can't be verified. Nothing was imported."
            case .ownCode:
                syncStatusMessage = "This sync data was exported from this device (your own pair code). Nothing was imported."
            case let .mismatch(expected, received):
                syncStatusMessage = "This sync data has pair code \(received), but you are paired with code \(expected). Nothing was imported. To pair with a different device, clear the partner pair code in Profile Preferences."
            }
        } catch {
            syncStatusMessage = "Could not import sync data: \(error.localizedDescription)"
        }
    }

    private func mergePartnerBundle(_ bundle: CoupleSyncBundle) {
        guard let activeProfile = profile else { return }
        if activeProfile.partnerPairCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            activeProfile.partnerPairCode = bundle.pairCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        }

        var mergedCount = 0
        for incoming in bundle.reviews {
            if let existing = CoupleSyncService.matchingReview(for: incoming, in: reviews) {
                existing.partnerSentiment = incoming.senderSentiment
                existing.partnerStars = incoming.senderStars
                existing.partnerDish = incoming.senderDish
                existing.partnerNotes = incoming.senderNotes
            } else {
                // You haven't rated this place yourself, so leave your side empty.
                let created = FoodReview(
                    placeId: incoming.placeId,
                    placeName: incoming.placeName,
                    cuisine: incoming.cuisine,
                    address: incoming.address,
                    visitedAt: incoming.visitedAt,
                    yourSentiment: nil,
                    yourStars: nil,
                    partnerSentiment: incoming.senderSentiment,
                    partnerStars: incoming.senderStars,
                    partnerDish: incoming.senderDish,
                    partnerNotes: incoming.senderNotes
                )
                modelContext.insert(created)
            }
            mergedCount += 1
        }

        // v1 bundles carried the sender's notes about the receiver, so only trust v2+.
        if bundle.version >= 2 {
            activeProfile.partnerFavoriteCuisines = bundle.favoriteCuisines
            activeProfile.partnerDislikes = bundle.dislikes
        }

        importJSONText = ""
        syncStatusMessage = "Merged \(mergedCount) ratings from \(bundle.senderName)!"
    }
}
