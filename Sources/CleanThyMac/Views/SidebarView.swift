import CleanThyMacCore
import SwiftUI

struct SidebarView: View {
    @Bindable var viewModel: CleanerViewModel

    var body: some View {
        List(selection: $viewModel.selectedDestination) {
            Section {
                NavigationLink(value: SidebarDestination.overview) {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.teal)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Smart Overview")
                                .font(.system(size: 13, weight: .semibold))
                            if let report = viewModel.scanReport {
                                Text("\(ByteFormat.string(report.selectedBytes)) selected")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(viewModel.diskOverview.volumeName)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                }
            }

            Section("Hidden Bloat Categories") {
                ForEach(BloatCategory.allCases) { category in
                    NavigationLink(value: SidebarDestination.category(category)) {
                        HStack(spacing: 10) {
                            Image(systemName: category.sfSymbol)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(color(for: category))
                                .frame(width: 22)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(category.displayName)
                                    .font(.system(size: 13, weight: .medium))
                                    .lineLimit(1)
                                if let report = viewModel.scanReport {
                                    let total = report.totalBytes(in: category)
                                    let selected = report.selectedBytes(in: category)
                                    Text(total == 0 ? "Clean" : "\(ByteFormat.string(selected)) / \(ByteFormat.string(total))")
                                        .font(.caption2)
                                        .foregroundStyle(selected > 0 ? color(for: category) : .secondary)
                                }
                            }

                            Spacer(minLength: 4)

                            if let report = viewModel.scanReport {
                                let total = report.totalBytes(in: category)
                                if total > 0 {
                                    Text(ByteFormat.string(total))
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(color(for: category).opacity(0.14), in: Capsule())
                                        .foregroundStyle(color(for: category))
                                }
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
            }

            Section("Activity") {
                NavigationLink(value: SidebarDestination.history) {
                    HStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 22)
                        Text("Audit History")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        if !viewModel.auditHistory.isEmpty {
                            Text("\(viewModel.auditHistory.count)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            permissionFooter
        }
    }

    @ViewBuilder
    private var permissionFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                viewModel.selectedDestination = .history
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "trophy.fill")
                        .font(.caption)
                        .foregroundStyle(.teal)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Lifetime Reclaimed")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(ByteFormat.string(viewModel.lifetimeStats.totalReclaimedBytes))
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)

            Divider()
            if let status = viewModel.scanReport?.permissionStatus, !status.hasFullDiskAccess {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Limited Disk Access", systemImage: "lock.shield")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                    Text("Some Mail/App paths were skipped by macOS privacy.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button("Grant Full Disk Access") {
                        viewModel.openFullDiskAccessSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.shield.fill")
                        .foregroundStyle(.teal)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Safety Guardrails Active")
                            .font(.caption.weight(.semibold))
                        Text("Documents, Desktop & Keychains locked")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
        }
        .padding(10)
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
