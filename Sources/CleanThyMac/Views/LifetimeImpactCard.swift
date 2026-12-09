import CleanThyMacCore
import SwiftUI

struct LifetimeImpactCard: View {
    let stats: LifetimeImpactStats
    var compact: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 14) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(
                            LinearGradient(
                                colors: [.teal.opacity(0.28), .mint.opacity(0.16)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: compact ? 42 : 48, height: compact ? 42 : 48)
                    Image(systemName: "trophy.fill")
                        .font(.system(size: compact ? 18 : 22, weight: .semibold))
                        .foregroundStyle(.teal)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Lifetime Space Reclaimed")
                        .font(.caption.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(.teal)

                    Text(ByteFormat.string(stats.totalReclaimedBytes))
                        .font(.system(size: compact ? 22 : 28, weight: .bold, design: .rounded).monospacedDigit())
                }

                Spacer()

                HStack(spacing: 10) {
                    metricBadge(
                        value: "\(stats.completedRunsCount)",
                        label: stats.completedRunsCount == 1 ? "Cleanup" : "Cleanups"
                    )
                    metricBadge(
                        value: "\(stats.totalItemsCleaned)",
                        label: stats.totalItemsCleaned == 1 ? "Item" : "Items"
                    )
                    if let lastDate = stats.lastCleanedAt {
                        metricBadge(
                            value: lastDate.formatted(.relative(presentation: .named)),
                            label: "Last Clean"
                        )
                    }
                }
            }

            if stats.totalReclaimedBytes > 0 {
                categoryBreakdownBar
            } else {
                Text("Dry-runs are excluded. Real cleanups automatically accumulate here across sessions.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(compact ? 14 : 18)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(.teal.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(.teal.opacity(0.22), lineWidth: 1)
                )
        )
    }

    @ViewBuilder
    private var categoryBreakdownBar: some View {
        let nonZeroCategories = BloatCategory.allCases.compactMap { category -> (BloatCategory, UInt64)? in
            let bytes = stats.bytesByCategory[category] ?? 0
            return bytes > 0 ? (category, bytes) : nil
        }

        if !nonZeroCategories.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        let total = max(1.0, Double(nonZeroCategories.reduce(0) { $0 + $1.1 }))
                        ForEach(nonZeroCategories, id: \.0) { category, bytes in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(color(for: category))
                                .frame(width: max(6, (Double(bytes) / total) * geo.size.width))
                        }
                    }
                }
                .frame(height: 8)

                HStack(spacing: 14) {
                    ForEach(nonZeroCategories, id: \.0) { category, bytes in
                        HStack(spacing: 5) {
                            Circle()
                                .fill(color(for: category))
                                .frame(width: 7, height: 7)
                            Text("\(shortName(for: category)): \(ByteFormat.string(bytes))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
            }
        }
    }

    private func metricBadge(value: String, label: String) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private func shortName(for category: BloatCategory) -> String {
        switch category {
        case .developerToolchain: return "Dev"
        case .hiddenSystemHogs: return "System"
        case .browserAndAppCaches: return "Apps"
        case .staleInstallers: return "Installers"
        }
    }

    private func color(for category: BloatCategory) -> Color {
        switch category {
        case .developerToolchain: return .blue
        case .hiddenSystemHogs: return .purple
        case .browserAndAppCaches: return .teal
        case .staleInstallers: return .orange
        }
    }
}
