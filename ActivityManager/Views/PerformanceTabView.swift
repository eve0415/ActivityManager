import SwiftUI

struct PerformanceTabView: View {
    @Bindable var viewModel: ProcessListViewModel

    var body: some View {
        NavigationSplitView {
            PerformanceSidebarView(
                selectedMetric: $viewModel.selectedPerformanceMetric,
                metrics: viewModel.systemMetrics,
                binary: viewModel.useBinaryUnits
            )
            .navigationSplitViewColumnWidth(min: 120, ideal: 140, max: 180)
        } detail: {
            PerformanceDetailView(viewModel: viewModel)
        }
        .toolbar(removing: .sidebarToggle)
    }
}
