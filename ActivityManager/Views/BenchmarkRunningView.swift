import Charts
import SwiftUI

struct BenchmarkRunningView: View {
  @Bindable var viewModel: BenchmarkViewModel
  var liveMetrics: SystemMetrics?

  private var tests: [BenchmarkTestDefinition] {
    viewModel.config.testDefinitions
  }

  private var formattedElapsed: String {
    let total = Int(viewModel.elapsedTime)
    let minutes = total / 60
    let seconds = total % 60
    if minutes > 0 {
      return String(format: "%dm %02ds", minutes, seconds)
    }
    return "\(seconds)s"
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        header
        progressSection
        Divider()
        testChecklist
        Divider()
        liveChart
        cancelButton
      }
      .padding()
    }
  }

  // MARK: - Header

  private var header: some View {
    HStack(alignment: .firstTextBaseline) {
      Text("Running Benchmark")
        .font(.title2)
        .fontWeight(.semibold)
      Spacer()
      Text(formattedElapsed)
        .font(.title3)
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }
  }

  // MARK: - Progress

  private var progressSection: some View {
    VStack(alignment: .leading, spacing: 4) {
      ProgressView(value: viewModel.progress?.overallFraction ?? 0)
        .tint(.accentColor)

      Text(viewModel.progress?.formattedPercentage ?? "0%")
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }
  }

  // MARK: - Test Checklist

  private var testChecklist: some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(tests) { test in
        testRow(test)
      }
    }
  }

  private func testRow(_ test: BenchmarkTestDefinition) -> some View {
    let completedResults = viewModel.progress?.completedResults ?? []
    let completedResult = completedResults.first { $0.id == test.id }
    let isCompleted = completedResult != nil
    let isCurrent = viewModel.currentTestID == test.id

    return HStack(spacing: 8) {
      if isCompleted {
        Image(systemName: "checkmark.circle.fill")
          .foregroundStyle(.green)
          .font(.callout)
      } else if isCurrent {
        Image(systemName: "play.circle.fill")
          .foregroundStyle(.blue)
          .font(.callout)
      } else {
        Image(systemName: "circle")
          .foregroundStyle(.secondary)
          .font(.callout)
      }

      Text(test.name)
        .font(.callout)

      Spacer()

      if let result = completedResult {
        if result.thermalWarning {
          Image(systemName: "thermometer.sun.fill")
            .foregroundStyle(.orange)
            .font(.caption)
        }
        Text(result.formattedScore)
          .font(.callout)
          .monospacedDigit()
      } else if isCurrent {
        Text("running\u{2026}")
          .font(.callout)
          .foregroundStyle(.secondary)
          .italic()
      }
    }
    .padding(.vertical, 2)
  }

  // MARK: - Live Chart

  @ViewBuilder
  private var liveChart: some View {
    if let metrics = liveMetrics, let subsystem = viewModel.currentSubsystem {
      GroupBox {
        switch subsystem {
        case .cpu:
          MetricGauge(
            label: "CPU Usage", value: metrics.totalCPUPercent,
            maxValue: 100, color: .blue,
            history: metrics.cpuHistory, isLarge: true)
        case .memory:
          MetricGauge(
            label: "Memory Pressure", value: metrics.memoryPressurePercent,
            maxValue: 100, color: .green,
            history: metrics.memoryHistory, isLarge: true)
        case .disk:
          ThroughputChart(
            primaryHistory: metrics.diskReadHistory,
            secondaryHistory: metrics.diskWriteHistory,
            primaryColor: .orange, secondaryColor: .orange.opacity(0.5),
            primaryLabel: "Read", secondaryLabel: "Write",
            isLarge: true,
            formatValue: { formatThroughput($0, binary: false) })
        case .network:
          ThroughputChart(
            primaryHistory: metrics.netInHistory,
            secondaryHistory: metrics.netOutHistory,
            primaryColor: .purple, secondaryColor: .purple.opacity(0.5),
            primaryLabel: "In", secondaryLabel: "Out",
            isLarge: true,
            formatValue: { formatThroughput($0, binary: false) })
        }
      }
    }
  }

  // MARK: - Cancel

  private var cancelButton: some View {
    HStack {
      Spacer()
      Button("Cancel", role: .destructive) {
        viewModel.cancelBenchmark()
      }
      .buttonStyle(.bordered)
      Spacer()
    }
  }
}
