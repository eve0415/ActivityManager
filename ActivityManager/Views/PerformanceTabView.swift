import SwiftUI

struct PerformanceTabView: View {
    @Bindable var viewModel: ProcessListViewModel

    var body: some View {
        VStack(spacing: 0) {
            PerformanceMetricStrip(
                selectedMetric: $viewModel.selectedPerformanceMetric,
                metrics: viewModel.systemMetrics,
                binary: viewModel.useBinaryUnits
            )
            Divider()
            PerformanceDetailView(viewModel: viewModel)
        }
    }
}
