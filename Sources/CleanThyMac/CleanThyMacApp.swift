import AppKit
import CleanThyMacCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        _ = ScreenshotRenderer.runIfRequested()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct CleanThyMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var viewModel = CleanerViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 960, minHeight: 640)
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1080, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Scan & Clean") {
                Button("Scan Mac") {
                    viewModel.startScan()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(viewModel.phase == .scanning || viewModel.phase == .applying)

                Button("Review & Apply Cleanup…") {
                    viewModel.openApproveSheet()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled((viewModel.scanReport?.selectedItems.isEmpty ?? true) || viewModel.phase != .presenting)
            }
        }
    }
}

struct ContentView: View {
    @Bindable var viewModel: CleanerViewModel

    var body: some View {
        NavigationSplitView {
            SidebarView(viewModel: viewModel)
                .navigationSplitViewColumnWidth(min: 265, ideal: 300, max: 340)
        } detail: {
            detailContent
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if viewModel.phase == .presenting, let report = viewModel.scanReport {
                    Button {
                        viewModel.openApproveSheet()
                    } label: {
                        Label("Clean \(ByteFormat.string(report.selectedBytes))", systemImage: "sparkles")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                    .disabled(report.selectedItems.isEmpty)
                }

                if viewModel.phase != .scanning && viewModel.phase != .applying {
                    Button {
                        viewModel.startScan()
                    } label: {
                        Label("Scan", systemImage: "arrow.clockwise")
                    }
                }
            }
        }
        .sheet(isPresented: $viewModel.showingApproveSheet) {
            ApproveApplySheet(viewModel: viewModel)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch viewModel.selectedDestination {
        case .overview:
            OverviewScanView(viewModel: viewModel)
        case .category(let category):
            if viewModel.phase == .applying {
                ApplyingView(progress: viewModel.cleanupProgress)
            } else if viewModel.phase == .completed {
                CompletionSummaryView(viewModel: viewModel)
            } else {
                CategoryDetailView(viewModel: viewModel, category: category)
            }
        case .history:
            AuditHistoryView(viewModel: viewModel)
        }
    }
}
