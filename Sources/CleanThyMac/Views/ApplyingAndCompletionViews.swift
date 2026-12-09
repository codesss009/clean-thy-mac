import CleanThyMacCore
import SwiftUI

struct ApplyingView: View {
    let progress: CleanupProgressUpdate?

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            ProgressView(
                value: Double(progress?.completedCount ?? 0),
                total: Double(max(1, progress?.totalCount ?? 1))
            )
            .progressViewStyle(.circular)
            .scaleEffect(1.4)
            .tint(.teal)

            Text("Applying Cleanup…")
                .font(.title2.weight(.bold))

            if let progress {
                Text(progress.currentTitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text("\(progress.completedCount) of \(progress.totalCount) • \(ByteFormat.string(progress.reclaimedBytesSoFar)) processed")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(32)
    }
}

struct CompletionSummaryView: View {
    @Bindable var viewModel: CleanerViewModel

    var body: some View {
        if let outcome = viewModel.cleanupOutcome {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        Image(systemName: outcome.dryRun ? "testtube.2" : "checkmark.seal.fill")
                            .font(.system(size: 54))
                            .foregroundStyle(outcome.dryRun ? .blue : .teal)

                        Text(outcome.dryRun ? "Dry-Run Simulation Complete" : "Mac Cleanup Complete")
                            .font(.system(size: 26, weight: .bold, design: .rounded))

                        Text("\(ByteFormat.string(outcome.totalReclaimedBytes)) \(outcome.dryRun ? "simulated for cleanup" : "reclaimed")")
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.teal)

                        if !outcome.dryRun {
                            Label(
                                "Lifetime Reclaimed: \(ByteFormat.string(viewModel.lifetimeStats.totalReclaimedBytes)) across \(viewModel.lifetimeStats.completedRunsCount) cleanup\(viewModel.lifetimeStats.completedRunsCount == 1 ? "" : "s")",
                                systemImage: "trophy.fill"
                            )
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(.teal.opacity(0.12), in: Capsule())
                            .foregroundStyle(.teal)
                        }

                        HStack(spacing: 16) {
                            statPill(label: "Processed", value: "\(outcome.succeededCount)", color: .teal)
                            statPill(label: "Skipped", value: "\(outcome.skippedCount)", color: .orange)
                            statPill(label: "Failed", value: "\(outcome.failedCount)", color: .red)
                        }
                        .padding(.top, 4)

                        HStack(spacing: 12) {
                            if !outcome.dryRun && outcome.deletionMode == .moveToTrash && outcome.succeededCount > 0 {
                                Button {
                                    viewModel.openTrash()
                                } label: {
                                    Label("Open Trash", systemImage: "trash")
                                }
                                .buttonStyle(.bordered)
                            }

                            Button("View Audit Log") {
                                viewModel.selectedDestination = .history
                            }
                            .buttonStyle(.bordered)

                            Button("Done") {
                                viewModel.returnToScanResultsOrIdle()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.teal)
                        }
                        .padding(.top, 6)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Item Results")
                            .font(.headline)

                        ForEach(outcome.results) { item in
                            HStack(spacing: 10) {
                                statusIcon(item.status)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(size: 13, weight: .medium))
                                    Text(statusSubtitle(item))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(ByteFormat.string(item.bytesReclaimed))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 6)
                            Divider()
                        }
                    }
                    .padding(16)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
                }
                .padding(28)
            }
        }
    }

    private func statPill(label: String, value: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(value)
                .fontWeight(.bold)
                .monospacedDigit()
            Text(label)
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(color.opacity(0.14), in: Capsule())
        .foregroundStyle(color)
    }

    @ViewBuilder
    private func statusIcon(_ status: CleanupItemStatus) -> some View {
        switch status {
        case .succeeded:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.teal)
        case .dryRunSimulated:
            Image(systemName: "circle.dashed").foregroundStyle(.blue)
        case .skipped:
            Image(systemName: "forward.circle.fill").foregroundStyle(.orange)
        case .failed:
            Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        }
    }

    private func statusSubtitle(_ item: CleanupItemResult) -> String {
        switch item.status {
        case .succeeded:
            return "\(item.methodDescription) • \(item.targetDescription)"
        case .dryRunSimulated:
            return "Simulated • \(item.targetDescription)"
        case .skipped(let reason):
            return "Skipped: \(reason)"
        case .failed(let error):
            return "Failed: \(error)"
        }
    }
}
