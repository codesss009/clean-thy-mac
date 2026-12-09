import CleanThyMacCore
import SwiftUI

struct AuditHistoryView: View {
    @Bindable var viewModel: CleanerViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Audit History")
                        .font(.title2.weight(.bold))
                    Text("Every cleanup and dry-run is logged locally in Application Support.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !viewModel.auditHistory.isEmpty {
                    Button("Clear Log", role: .destructive) {
                        viewModel.clearAuditHistory()
                    }
                    .controlSize(.small)
                }
            }
            .padding(16)
            .background(.bar)
            Divider()

            LifetimeImpactCard(stats: viewModel.lifetimeStats, compact: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

            if viewModel.auditHistory.isEmpty {
                ContentUnavailableView(
                    "No Cleanup Runs Logged",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Completed cleanups and dry-runs will appear here for full accountability.")
                )
            } else {
                List(viewModel.auditHistory) { entry in
                    DisclosureGroup {
                        ForEach(entry.items) { item in
                            HStack {
                                Text(item.title)
                                    .font(.caption)
                                Spacer()
                                Text(item.methodDescription)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(ByteFormat.string(item.bytesReclaimed))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(entry.timestamp.formatted(date: .abbreviated, time: .shortened))
                                        .font(.subheadline.weight(.semibold))
                                    if entry.dryRun {
                                        Text("DRY-RUN")
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(.blue.opacity(0.15), in: Capsule())
                                            .foregroundStyle(.blue)
                                    }
                                }
                                Text("\(entry.deletionMode.title) • \(entry.succeededCount) succeeded, \(entry.skippedCount) skipped, \(entry.failedCount) failed")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(ByteFormat.string(entry.totalReclaimedBytes))
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(.teal)
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .onAppear {
            Task { await viewModel.loadAuditHistory() }
        }
    }
}
