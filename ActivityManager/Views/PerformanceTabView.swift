import SwiftUI

struct PerformanceTabView: View {
    @Bindable var viewModel: ProcessListViewModel

    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            PerformanceSidebarView(
                selectedMetric: $viewModel.selectedPerformanceMetric,
                metrics: viewModel.systemMetrics,
                binary: viewModel.useBinaryUnits
            )
            .navigationSplitViewColumnWidth(min: 120, ideal: 140, max: 180)
        } detail: {
            PerformanceDetailView(viewModel: viewModel)
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar(removing: .sidebarToggle)
    }
}
