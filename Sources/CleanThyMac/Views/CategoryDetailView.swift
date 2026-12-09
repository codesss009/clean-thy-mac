import AppKit
import CleanThyMacCore
import SwiftUI

struct CategoryDetailView: View {
    @Bindable var viewModel: CleanerViewModel
    let category: BloatCategory

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if viewModel.phase == .scanning {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Scan in progress…")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.scanReport == nil {
                ContentUnavailableView {
                    Label("No Scan Results Yet", systemImage: category.sfSymbol)
                } description: {
                    Text("Run a Mac scan to inspect hidden bloat in \(category.displayName).")
                } actions: {
                    Button("Scan Mac") {
                        viewModel.startScan()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                }
            } else {
                let items = viewModel.filteredItems(for: category)
                if items.isEmpty {
                    ContentUnavailableView(
                        "Nothing Found Here",
                        systemImage: "checkmark.circle",
                        description: Text("No items matched your filter in \(category.displayName).")
                    )
                } else {
                    List {
                        ForEach(items) { item in
                            ScanItemRow(
                                item: item,
                                onToggle: { viewModel.toggleSelection(for: item.id) },
                                onReveal: { viewModel.revealInFinder(item) }
                            )
                            .listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14))
                        }
                    }
                    .listStyle(.inset)
                }
            }
        }
    }

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Image(systemName: category.sfSymbol)
                    .font(.title)
                    .foregroundStyle(.teal)

                VStack(alignment: .leading, spacing: 2) {
                    Text(category.displayName)
                        .font(.title2.weight(.bold))
                    Text(category.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if let report = viewModel.scanReport {
                    let selectedBytes = report.selectedBytes(in: category)
                    let totalBytes = report.totalBytes(in: category)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(ByteFormat.string(selectedBytes)) selected")
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.teal)
                        Text("of \(ByteFormat.string(totalBytes)) total")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack(spacing: 10) {
                TextField("Filter items or paths…", text: $viewModel.searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 260)

                Picker("Sort", selection: $viewModel.sortOrder) {
                    ForEach(ItemSortOrder.allCases) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
                .labelsHidden()
                .frame(width: 145)

                Toggle("Selected", isOn: $viewModel.showSelectedOnly)
                    .toggleStyle(.checkbox)

                Spacer()

                if viewModel.scanReport != nil {
                    Button("Select Safe") {
                        viewModel.selectSafeOnly(in: category)
                    }
                    .controlSize(.small)

                    Button("Select All") {
                        viewModel.selectAll(in: category)
                    }
                    .controlSize(.small)

                    Button("Deselect") {
                        viewModel.deselectAll(in: category)
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(16)
        .background(.bar)
    }
}

private struct ScanItemRow: View {
    let item: ScanItem
    let onToggle: () -> Void
    let onReveal: () -> Void

    @State private var showingRationale = false

    var body: some View {
        HStack(spacing: 12) {
            Toggle(isOn: Binding(get: { item.isSelected }, set: { _ in onToggle() })) {
                EmptyView()
            }
            .toggleStyle(.checkbox)
            .labelsHidden()

            itemIcon
                .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)

                    riskBadge

                    if item.isRunningAppConflict {
                        Label("App Running", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.orange.opacity(0.16), in: Capsule())
                            .foregroundStyle(.orange)
                    }

                    if item.requiresAdmin {
                        Label("Admin", systemImage: "lock.fill")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.purple.opacity(0.14), in: Capsule())
                            .foregroundStyle(.purple)
                    }
                }

                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if let path = item.path {
                    Text(path.path)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer()

            Text(item.sizeBytes > 0 ? ByteFormat.string(item.sizeBytes) : "Purgeable")
                .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(.primary)

            Button {
                showingRationale.toggle()
            } label: {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Why is this safe or hidden?")
            .popover(isPresented: $showingRationale, arrowEdge: .trailing) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(item.title)
                        .font(.headline)
                    Text(item.rationale)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let path = item.path {
                        Text(path.path)
                            .font(.caption2.monospaced())
                            .textSelection(.enabled)
                            .padding(6)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .padding(14)
                .frame(width: 320)
            }

            if item.path != nil {
                Button {
                    onReveal()
                } label: {
                    Image(systemName: "folder")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Reveal in Finder")
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var itemIcon: some View {
        if let path = item.path {
            Image(nsImage: IconCache.icon(forPath: path.path))
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "clock.arrow.2.circlepath")
                .font(.title2)
                .foregroundStyle(.purple)
        }
    }

    private var riskBadge: some View {
        let color: Color = {
            switch item.risk {
            case .safe: return .teal
            case .caution: return .orange
            case .reviewRequired: return .red
            }
        }()

        return Text(item.risk.label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }
}

@MainActor
private enum IconCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 250
        return c
    }()

    static func icon(forPath path: String) -> NSImage {
        let key = path as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 32, height: 32)
        cache.setObject(icon, forKey: key)
        return icon
    }
}
