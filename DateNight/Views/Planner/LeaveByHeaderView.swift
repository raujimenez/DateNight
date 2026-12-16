import SwiftUI
import DateNightCore

/// "Leave by" block at the top of the Tonight planner; tap to edit the anchor time.
struct LeaveByHeaderView: View {
    @Environment(\.colorScheme) private var scheme
    let vm: ItineraryViewModel
    let accentColor: Color
    let onEdit: () -> Void

    var body: some View {
        Button {
            onEdit()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    Text("LEAVE BY")
                        .font(.caption.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(accentColor)

                    Spacer()

                    HStack(spacing: 4) {
                        Text(vm.anchorTime.formatted(date: .abbreviated, time: .shortened))
                        Image(systemName: "pencil")
                            .font(.caption2)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(DateNightTheme.surface(scheme), in: Capsule())
                    .overlay(Capsule().strokeBorder(DateNightTheme.border(scheme), lineWidth: 1))
                }

                Text(vm.timeline.leaveHomeAt.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 46, weight: .bold, design: .serif))
                    .foregroundStyle(.primary)
                    .monospacedDigit()

                HStack(spacing: 8) {
                    Label("\(vm.driveToFirstMinutes + vm.driveBetweenMinutes) min drive", systemImage: "car.fill")
                        .foregroundStyle(DateNightTheme.indigo)
                    Text("·").foregroundStyle(.tertiary)
                    Text("Ends \(vm.timeline.finishAt.formatted(date: .omitted, time: .shortened))")
                        .foregroundStyle(.secondary)
                    if let dinner = vm.selectedDinner {
                        Text("·").foregroundStyle(.tertiary)
                        Text(dinner.estimatedCostForTwo)
                            .fontWeight(.semibold)
                            .foregroundStyle(DateNightTheme.sage)
                    }
                }
                .font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
