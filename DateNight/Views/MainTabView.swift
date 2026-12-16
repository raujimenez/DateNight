import SwiftUI
import SwiftData
import CoreLocation

struct MainTabView: View {
    @Environment(LocationManager.self) private var locationManager
    @Query private var profiles: [CoupleProfile]

    private var homeCoordinate: CLLocationCoordinate2D? {
        guard let p = profiles.first, p.hasHomeCoordinate else { return nil }
        return CLLocationCoordinate2D(latitude: p.homeLatitude, longitude: p.homeLongitude)
    }

    var body: some View {
        TabView {
            DatePlannerView()
                .tabItem {
                    Label("Tonight", systemImage: "calendar")
                }

            RatingsListView()
                .tabItem {
                    Label("Food & Us", systemImage: "heart")
                }
        }
        .tint(DateNightTheme.rose)
        .task(id: profiles.first.map { "\($0.hasHomeCoordinate)-\($0.homeLatitude)-\($0.homeLongitude)" }) {
            locationManager.homeCoordinate = homeCoordinate
        }
    }
}

// MARK: - Editorial Solid-Color Palette (Zero Gradients)

enum DateNightTheme {
    /// Rich Wine-Rose primary accent (eye-catching, warm, never neon)
    static let rose = Color(red: 0.78, green: 0.24, blue: 0.35)
    /// Warm Ochre for dining & star ratings
    static let ochre = Color(red: 0.80, green: 0.48, blue: 0.17)
    /// Deep Slate-Indigo for events & venues
    static let indigo = Color(red: 0.21, green: 0.27, blue: 0.48)
    /// Classic Cinema Burgundy for AMC mode
    static let crimson = Color(red: 0.62, green: 0.11, blue: 0.20)
    /// Sage Green for budget & route-distance pills
    static let sage = Color(red: 0.18, green: 0.50, blue: 0.38)
    /// Back-compat alias (kept solid, zero gradient)
    static let coral = ochre

    static let heroGradient = LinearGradient(colors: [rose, rose], startPoint: .top, endPoint: .bottom)
    static let cinemaGradient = LinearGradient(colors: [crimson, crimson], startPoint: .top, endPoint: .bottom)
    static let coupleGradient = LinearGradient(colors: [indigo, indigo], startPoint: .top, endPoint: .bottom)

    static func canvas(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.08, green: 0.07, blue: 0.08)
            : Color(red: 0.98, green: 0.97, blue: 0.95) // Warm alabaster cream
    }

    static func surface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.13, green: 0.12, blue: 0.13)
            : Color.white
    }

    static func border(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.09)
            : Color(red: 0.91, green: 0.89, blue: 0.85)
    }
}

/// Calm, solid editorial background adapting gracefully to Light (warm cream) and Dark (velvet charcoal).
struct DateNightBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    var accent: Color = DateNightTheme.rose

    var body: some View {
        DateNightTheme.canvas(scheme)
            .ignoresSafeArea()
    }
}

/// Crisp flat editorial surface card with subtle warm hairline border (zero gradients, zero widget glow).
struct GlassCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DateNightTheme.surface(scheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(DateNightTheme.border(scheme), lineWidth: 1)
            )
            .contentShape(Rectangle())
    }
}

/// Crisp solid-tinted icon badge (no gradients).
struct IconMedallion: View {
    let systemName: String
    let colors: [Color]
    var size: CGFloat = 38

    var body: some View {
        let base = colors.first ?? DateNightTheme.rose
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(base.opacity(0.13))
                .frame(width: size, height: size)
            Image(systemName: systemName)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(base)
        }
    }
}

/// Editorial section title.
struct SectionTitle: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
    }
}
