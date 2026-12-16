import SwiftUI
import SwiftData

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    var next: AppearanceMode {
        switch self {
        case .system: return .dark
        case .dark: return .light
        case .light: return .system
        }
    }
}

@main
struct DateNightApp: App {
    @State private var locationManager = LocationManager()
    @State private var apiKeys = APIKeySettings()
    @AppStorage("appearanceMode") private var appearanceModeRaw: String = AppearanceMode.system.rawValue

    private var appearanceMode: AppearanceMode {
        AppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environment(locationManager)
                .environment(apiKeys)
                .preferredColorScheme(appearanceMode.colorScheme)
                .onAppear {
                    locationManager.requestLocation()
                }
        }
        .modelContainer(for: [
            DatePlan.self,
            FoodReview.self,
            CoupleProfile.self,
            FavoriteTheater.self
        ])
    }
}
