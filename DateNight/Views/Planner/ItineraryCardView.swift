import SwiftUI
import SwiftData
import DateNightCore

/// Connected two-stop itinerary card (event / AMC + dinner) on the Tonight planner.
struct ItineraryCardView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.colorScheme) private var scheme
    @Bindable var vm: ItineraryViewModel
    @Binding var proximityMode: DiningProximityMode
    let favoriteTheaters: [FavoriteTheater]
    let isSpinning: Bool
    let accentColor: Color
    let quickShowtimeSlots: [String]
    let onPickEvent: () -> Void
    let onPickDinner: () -> Void
    let onSpin: () -> Void
    let onSelectFavorite: (FavoriteTheater) -> Void
    let onSelectShowtime: (_ movie: String, _ label: String) -> Void
    let onOpenLive: (URL?) -> Void

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                // Header with 1-tap Order Flip
                HStack {
                    Text("Your Evening")
                        .font(.subheadline.weight(.bold))
                    Spacer()
                    Button {
                        withAnimation(.snappy) {
                            vm.order = (vm.order == .dinnerThenEvent) ? .eventThenDinner : .dinnerThenEvent
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(vm.order.rawValue)
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.caption2.bold())
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(accentColor.opacity(0.11), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                // Event / AMC Stop Row
                VStack(alignment: .leading, spacing: 10) {
                    Button { onPickEvent() } label: {
                        HStack(spacing: 14) {
                            IconMedallion(
                                systemName: vm.nightMode == .amcMovie ? "film.fill" : "sparkles",
                                colors: [vm.nightMode == .amcMovie ? DateNightTheme.crimson : DateNightTheme.indigo]
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(vm.nightMode == .amcMovie ? "AMC THEATER" : "ACTIVITY")
                                    .font(.caption2.weight(.bold))
                                    .tracking(0.6)
                                    .foregroundStyle(.secondary)
                                Text(vm.selectedEvent?.name ?? (vm.nightMode == .amcMovie ? "Tap to pick AMC" : "Tap to choose event"))
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if let event = vm.selectedEvent {
                                    Text(event.address)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    // AMC Favorites & Showtimes inline when AMC Movie mode is active
                    if vm.nightMode == .amcMovie {
                        if !favoriteTheaters.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(favoriteTheaters) { fav in
                                        Button { onSelectFavorite(fav) } label: {
                                            Label(fav.name, systemImage: "star.fill")
                                                .font(.caption2.weight(.semibold))
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 5)
                                                .background(DateNightTheme.crimson.opacity(0.11), in: Capsule())
                                                .foregroundStyle(DateNightTheme.crimson)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        if vm.isLoadingShowtimes {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.mini)
                                Text("Loading showtimes...").font(.caption).foregroundStyle(.secondary)
                            }
                        } else if !vm.liveShowings.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(vm.liveShowings.prefix(8)) { showing in
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(showing.title).font(.caption.weight(.semibold)).lineLimit(1)
                                            HStack(spacing: 4) {
                                                ForEach(showing.times.prefix(3), id: \.self) { t in
                                                    let picked = vm.movieTitle == showing.title && vm.showtimeLabel == t
                                                    Button(t) { onSelectShowtime(showing.title, t) }
                                                        .font(.caption2.weight(.semibold).monospacedDigit())
                                                        .padding(.horizontal, 8)
                                                        .padding(.vertical, 4)
                                                        .background(picked ? DateNightTheme.crimson : DateNightTheme.canvas(scheme), in: Capsule())
                                                        .foregroundStyle(picked ? .white : .primary)
                                                }
                                            }
                                        }
                                        .padding(9)
                                        .background(DateNightTheme.canvas(scheme), in: RoundedRectangle(cornerRadius: 12))
                                    }
                                }
                            }
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(quickShowtimeSlots, id: \.self) { slot in
                                        let picked = vm.showtimeLabel == slot
                                        Button(slot) { onSelectShowtime(vm.selectedEvent?.name ?? "AMC Movie", slot) }
                                            .font(.caption2.weight(.semibold).monospacedDigit())
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(picked ? DateNightTheme.crimson : DateNightTheme.canvas(scheme), in: Capsule())
                                            .foregroundStyle(picked ? .white : .primary)
                                    }
                                }
                            }
                        }

                        HStack(spacing: 14) {
                            Button("Open AMC App") { AMCLauncher.open() }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DateNightTheme.crimson)
                            if let theater = vm.selectedEvent {
                                Button("Live Times") {
                                    let q = "\(theater.name) showtimes today".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "AMC+showtimes"
                                    onOpenLive(URL(string: "https://www.google.com/search?q=\(q)"))
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(DateNightTheme.indigo)

                                if !favoriteTheaters.contains(where: { $0.name == theater.name }) {
                                    Button("Favorite AMC") {
                                        modelContext.insert(
                                            FavoriteTheater(
                                                name: theater.name,
                                                address: theater.address,
                                                latitude: theater.latitude,
                                                longitude: theater.longitude
                                            )
                                        )
                                    }
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if let walletURL = URL(string: "shoebox://") {
                                Link("Wallet", destination: walletURL)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }

                Divider()

                // Dinner Stop Row with Inline Spin & Clean Proximity Toggle
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        Button { onPickDinner() } label: {
                            HStack(spacing: 14) {
                                if let dinner = vm.selectedDinner {
                                    PlaceThumbnailView(place: dinner, size: CGSize(width: 44, height: 44), cornerRadius: 11)
                                } else {
                                    IconMedallion(systemName: "fork.knife", colors: [DateNightTheme.ochre])
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("DINNER")
                                        .font(.caption2.weight(.bold))
                                        .tracking(0.6)
                                        .foregroundStyle(.secondary)
                                    Text(vm.selectedDinner?.name ?? "Tap to pick or spin")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if let dinner = vm.selectedDinner {
                                        Text("\(dinner.estimatedCostForTwo) · \(dinner.address)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    } else {
                                        Text("Skips chains & spots your partner disliked")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            onSpin()
                        } label: {
                            HStack(spacing: 4) {
                                if isSpinning {
                                    ProgressView().controlSize(.mini).tint(.white)
                                } else {
                                    Image(systemName: "dice.fill")
                                        .font(.caption)
                                }
                                Text("Spin")
                                    .font(.caption.weight(.bold))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(DateNightTheme.ochre, in: Capsule())
                            .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .disabled(isSpinning)
                    }

                    // Subtle inline Near Event / Along the Way pill toggle
                    HStack(spacing: 6) {
                        ForEach(DiningProximityMode.allCases) { mode in
                            let selected = proximityMode == mode
                            Button {
                                withAnimation(.snappy) { proximityMode = mode }
                            } label: {
                                Text(mode.rawValue)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(selected ? DateNightTheme.sage.opacity(0.16) : Color.clear, in: Capsule())
                                    .foregroundStyle(selected ? DateNightTheme.sage : .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                }
            }
        }
    }
}
