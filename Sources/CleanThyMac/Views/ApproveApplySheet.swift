import CleanThyMacCore
import SwiftUI

struct ApproveApplySheet: View {
    @Bindable var viewModel: CleanerViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let selected = viewModel.scanReport?.selectedItems ?? []
        let totalBytes = viewModel.scanReport?.selectedBytes ?? 0
        let cautionOrReviewCount = selected.filter { $0.risk != .safe }.count
        let adminCount = selected.filter(\.requiresAdmin).count
        let runningCount = selected.filter(\.isRunningAppConflict).count

        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Approve & Apply Cleanup")
                        .font(.title2.weight(.bold))
                    Text("\(selected.count) items selected • \(ByteFormat.string(totalBytes)) to reclaim")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Divider()

            // Category summary
            VStack(alignment: .leading, spacing: 8) {
                Text("Breakdown by Category")
                    .font(.headline)

                ForEach(BloatCategory.allCases) { cat in
                    let catItems = selected.filter { $0.category == cat }
                    if !catItems.isEmpty {
                        let catBytes = catItems.reduce(0) { $0 + $1.sizeBytes }
                        HStack {
                            Label(cat.displayName, systemImage: cat.sfSymbol)
                                .font(.subheadline)
                            Spacer()
                            Text("\(catItems.count) items • \(ByteFormat.string(catBytes))")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(12)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))

            // Warnings
            if cautionOrReviewCount > 0 || adminCount > 0 || runningCount > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    if cautionOrReviewCount > 0 {
                        Label("\(cautionOrReviewCount) item(s) are marked Caution or Review Required.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    if adminCount > 0 {
                        Label("\(adminCount) Time Machine snapshot(s) will request macOS administrator approval.", systemImage: "lock.fill")
                            .foregroundStyle(.purple)
                    }
                    if runningCount > 0 && viewModel.skipRunningApps {
                        Label("\(runningCount) running app cache(s) will be safely skipped unless unchecked below.", systemImage: "app.badge")
                            .foregroundStyle(.blue)
                    }
                }
                .font(.caption)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            }

            // Deletion options
            VStack(alignment: .leading, spacing: 10) {
                Text("Deletion Method")
                    .font(.headline)

                Picker("Deletion Method", selection: $viewModel.deletionMode) {
                    ForEach(DeletionMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if viewModel.deletionMode == .permanentDelete && !viewModel.dryRunMode {
                    Label("Permanent deletion bypasses macOS Trash and cannot be undone.", systemImage: "trash.slash.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.red)
                }

                Toggle("Dry-Run Simulation (preview changes without deleting anything)", isOn: $viewModel.dryRunMode)
                    .font(.subheadline)

                Toggle("Automatically skip caches of currently running apps", isOn: $viewModel.skipRunningApps)
                    .font(.subheadline)
            }

            Spacer(minLength: 4)

            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button {
                    viewModel.applyApprovedCleanup()
                } label: {
                    Text(applyButtonTitle(bytes: totalBytes))
                        .fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
                .tint(viewModel.deletionMode == .permanentDelete && !viewModel.dryRunMode ? .red : .teal)
                .disabled(selected.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 540)
    }

    private func applyButtonTitle(bytes: UInt64) -> String {
        let size = ByteFormat.string(bytes)
        if viewModel.dryRunMode {
            return "Simulate Cleanup (\(size))"
        }
        switch viewModel.deletionMode {
        case .moveToTrash:
            return "Move \(size) to Trash"
        case .permanentDelete:
            return "Permanently Delete \(size)"
        }
    }
}
