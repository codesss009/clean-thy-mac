import Charts
import CleanThyMacCore
import SwiftUI

struct OverviewScanView: View {
    @Bindable var viewModel: CleanerViewModel

    var body: some View {
        switch viewModel.phase {
        case .idle:
            idleView
        case .scanning:
            scanningView
        case .presenting:
            presentingOverview
        case .applying:
            ApplyingView(progress: viewModel.cleanupProgress)
        case .completed:
            CompletionSummaryView(viewModel: viewModel)
        }
    }

    private var idleView: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .stroke(Color.teal.opacity(0.18), lineWidth: 16)
                            .frame(width: 160, height: 160)

                        let usedRatio = viewModel.diskOverview.totalBytes > 0
                            ? Double(viewModel.diskOverview.usedBytes) / Double(viewModel.diskOverview.totalBytes)
                            : 0
                        Circle()
                            .trim(from: 0, to: min(1.0, usedRatio))
                            .stroke(
                                AngularGradient(
                                    colors: [.teal, .cyan, .blue],
                                    center: .center
                                ),
                                style: StrokeStyle(lineWidth: 16, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .frame(width: 160, height: 160)

                        VStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 30, weight: .semibold))
                                .foregroundStyle(.teal)
                            Text(ByteFormat.string(viewModel.diskOverview.availableBasicBytes))
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                            Text("Free Space")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text("Find Hidden macOS Storage Bloat")
                        .font(.system(size: 26, weight: .bold, design: .rounded))

                    Text("Safely uncover Xcode caches, APFS local snapshots, orphaned app leftovers, and regenerable caches that don't surface clearly in Finder.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 540)

                    HStack(spacing: 14) {
                        Button {
                            viewModel.startScan()
                        } label: {
                            Label("Scan Mac", systemImage: "magnifyingglass")
                                .font(.system(size: 15, weight: .semibold))
                                .padding(.horizontal, 22)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.teal)
                        .controlSize(.large)
                    }
                    .padding(.top, 4)
                }
                .padding(.top, 16)

                diskBarCard

                LifetimeImpactCard(stats: viewModel.lifetimeStats)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    ForEach(BloatCategory.allCases) { category in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: category.sfSymbol)
                                    .font(.title3)
                                    .foregroundStyle(color(for: category))
                                Text(category.displayName)
                                    .font(.headline)
                            }
                            Text(category.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
                    }
                }

                safetyGuaranteeBanner
            }
            .padding(28)
        }
    }

    private var scanningView: some View {
        VStack(spacing: 24) {
            Spacer()

            ZStack {
                Circle()
                    .stroke(Color.teal.opacity(0.15), lineWidth: 14)
                    .frame(width: 170, height: 170)

                let progressFraction: Double = {
                    guard let p = viewModel.scanProgress, p.totalCategories > 0 else { return 0.15 }
                    return max(0.12, Double(p.completedCategories) / Double(p.totalCategories))
                }()

                Circle()
                    .trim(from: 0, to: progressFraction)
                    .stroke(Color.teal, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 170, height: 170)
                    .animation(.spring(duration: 0.45), value: progressFraction)

                VStack(spacing: 4) {
                    Text(ByteFormat.string(viewModel.scanProgress?.discoveredBytes ?? 0))
                        .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                    Text("\(viewModel.scanProgress?.discoveredItemCount ?? 0) items found")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 8) {
                Text("Scanning Hidden Bloat…")
                    .font(.title2.weight(.bold))
                Text(viewModel.scanProgress?.currentLabel ?? "Inspecting caches…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 460)
            }

            ProgressView(
                value: Double(viewModel.scanProgress?.completedCategories ?? 0),
                total: Double(max(1, viewModel.scanProgress?.totalCategories ?? 4))
            )
            .progressViewStyle(.linear)
            .frame(maxWidth: 340)
            .tint(.teal)

            Button("Cancel Scan") {
                viewModel.cancelScan()
            }
            .buttonStyle(.bordered)

            Spacer()
        }
        .padding(32)
    }

    @ViewBuilder
    private var presentingOverview: some View {
        if let report = viewModel.scanReport {
            ScrollView {
                VStack(spacing: 22) {
                    // Hero summary card
                    HStack(spacing: 26) {
                        categoryChart(report: report)
                            .frame(width: 170, height: 170)

                        VStack(alignment: .leading, spacing: 10) {
                            Text("Ready to Review & Approve")
                                .font(.caption.weight(.semibold))
                                .textCase(.uppercase)
                                .foregroundStyle(.teal)

                            Text("\(ByteFormat.string(report.totalReclaimableBytes)) Found")
                                .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())

                            Text("\(report.selectedItems.count) of \(report.items.count) items selected (\(ByteFormat.string(report.selectedBytes)) ready for safe cleanup). Caution and download items require your explicit opt-in.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                            HStack(spacing: 10) {
                                Button {
                                    viewModel.openApproveSheet()
                                } label: {
                                    Label("Review & Apply (\(ByteFormat.string(report.selectedBytes)))", systemImage: "checkmark.shield")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.teal)
                                .disabled(report.selectedItems.isEmpty)

                                Button("Select Safe Only") {
                                    viewModel.selectSafeOnly()
                                }
                                .buttonStyle(.bordered)

                                Button("Rescan") {
                                    viewModel.startScan()
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(.top, 4)
                        }
                        Spacer()
                    }
                    .padding(22)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 18))

                    diskBarCard

                    LifetimeImpactCard(stats: viewModel.lifetimeStats, compact: true)

                    // Category cards grid
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                        ForEach(BloatCategory.allCases) { category in
                            let catItems = report.items(in: category)
                            let catBytes = report.totalBytes(in: category)
                            let selectedBytes = report.selectedBytes(in: category)

                            Button {
                                viewModel.selectedDestination = .category(category)
                            } label: {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Image(systemName: category.sfSymbol)
                                            .font(.title2)
                                            .foregroundStyle(color(for: category))
                                        Spacer()
                                        Text(ByteFormat.string(catBytes))
                                            .font(.title3.weight(.bold).monospacedDigit())
                                    }

                                    Text(category.displayName)
                                        .font(.headline)
                                        .foregroundStyle(.primary)

                                    HStack {
                                        Text("\(catItems.count) items • \(ByteFormat.string(selectedBytes)) selected")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(26)
            }
        }
    }

    @ViewBuilder
    private func categoryChart(report: ScanReport) -> some View {
        let slices = BloatCategory.allCases.compactMap { cat -> (BloatCategory, UInt64)? in
            let bytes = report.totalBytes(in: cat)
            return bytes > 0 ? (cat, bytes) : nil
        }

        if slices.isEmpty {
            ZStack {
                Circle()
                    .stroke(Color.teal.opacity(0.25), lineWidth: 18)
                VStack {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.teal)
                    Text("Clean!")
                        .font(.headline)
                }
            }
        } else {
            ZStack {
                Chart(slices, id: \.0) { item in
                    SectorMark(
                        angle: .value("Size", Double(item.1)),
                        innerRadius: .ratio(0.62),
                        angularInset: 2
                    )
                    .foregroundStyle(color(for: item.0))
                    .cornerRadius(4)
                }
                .chartLegend(.hidden)

                VStack(spacing: 2) {
                    Text(ByteFormat.string(report.selectedBytes))
                        .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
                    Text("Selected")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var diskBarCard: some View {
        let ov = viewModel.diskOverview
        let total = max(1, Double(ov.totalBytes))
        let usedFraction = min(1.0, Double(ov.usedBytes) / total)

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(ov.volumeName, systemImage: "internaldrive")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(ByteFormat.string(ov.availableBasicBytes)) free of \(ByteFormat.string(ov.totalBytes))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(.quaternary)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(LinearGradient(colors: [.blue, .teal], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, geo.size.width * usedFraction))
                }
            }
            .frame(height: 10)

            if ov.purgeableEstimatedBytes > 1_000_000 {
                Text("macOS reports ~\(ByteFormat.string(ov.purgeableEstimatedBytes)) in purgeable space (often APFS local snapshots & system caches).")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
    }

    private var safetyGuaranteeBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield.fill")
                .font(.title2)
                .foregroundStyle(.teal)
            VStack(alignment: .leading, spacing: 2) {
                Text("Protected Folders Never Touched")
                    .font(.subheadline.weight(.semibold))
                Text("System roots, Documents, Desktop, Pictures, SSH keys, Keychains, browser cookies/logins, and symlink targets are blocked by an immutable policy—and everything moves to Trash by default.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(.teal.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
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
