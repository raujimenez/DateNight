import SwiftUI

struct MainTabView: View {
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
    }
}

// MARK: - Editorial Solid-Color Palette (Zero Gradients)

