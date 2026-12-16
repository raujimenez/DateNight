import SwiftUI
import SwiftData
import DateNightCore

struct SavedDatePlansSheet: View {
    @Environment(\.dismiss) private var dismiss

    let plans: [DatePlan]
    let onLoad: (DatePlan) -> Void
    let onDelete: (DatePlan) -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                DateNightBackdrop()

                if plans.isEmpty {
                    ContentUnavailableView(
                        "No Saved Dates",
                        systemImage: "bookmark",
                        description: Text("Save a date from the ••• menu and it'll appear here.")
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(plans) { plan in
                                Button { onLoad(plan) } label: {
                                    GlassCard {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack {
                                                Text(plan.scheduledDate.formatted(date: .abbreviated, time: .shortened))
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(DateNightTheme.rose)
                                                Spacer()
                                                Text(plan.order.rawValue)
                                                    .font(.caption2.weight(.medium))
                                                    .foregroundStyle(.secondary)
                                            }
                                            Text(plan.title)
                                                .font(.headline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                            if !plan.dinnerAddress.isEmpty {
                                                Text(plan.dinnerAddress)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                            HStack {
                                                Text("Tap to load")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(DateNightTheme.indigo)
                                                Spacer()
                                                Button(role: .destructive) {
                                                    onDelete(plan)
                                                } label: {
                                                    Image(systemName: "trash")
                                                        .font(.caption)
                                                }
                                            }
                                            .padding(.top, 2)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(18)
                    }
                }
            }
            .navigationTitle("Saved Dates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
