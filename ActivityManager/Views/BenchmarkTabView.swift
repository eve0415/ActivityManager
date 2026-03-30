import SwiftUI

struct BenchmarkTabView: View {
  @Bindable var viewModel: BenchmarkViewModel
  var liveMetrics: SystemMetrics?

  var body: some View {
    Group {
      switch viewModel.state {
      case .idle:
        BenchmarkIdleView(viewModel: viewModel)
      case .running:
        BenchmarkRunningView(viewModel: viewModel, liveMetrics: liveMetrics)
      case .results:
        BenchmarkResultsView(viewModel: viewModel)
      }
    }
    .animation(.easeInOut(duration: 0.3), value: viewModel.state)
  }
}
