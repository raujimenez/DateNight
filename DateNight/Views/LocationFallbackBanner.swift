import SwiftUI

/// Small banner shown when the planner is using the Dallas default instead of the user's location.
struct LocationFallbackBanner: View {
    @Environment(LocationManager.self) private var locationManager

    var body: some View {
        if locationManager.isAwaitingPermission {
            Label("Allow location access to start drive times from where you are.", systemImage: "location")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if locationManager.isUsingFallbackLocation {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "location.slash.fill")
                Text(locationManager.fallbackMessage)
                    .font(.caption)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if locationManager.isDeniedOrRestricted,
                   let url = URL(string: UIApplication.openSettingsURLString) {
                    Link("Settings", destination: url)
                        .font(.caption.weight(.semibold))
                } else {
                    Button("Retry") { locationManager.requestLocation() }
                        .font(.caption.weight(.semibold))
                }
            }
            .padding(10)
            .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
            .foregroundStyle(.orange)
        }
    }
}
