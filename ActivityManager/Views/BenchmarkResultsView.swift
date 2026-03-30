import SwiftUI

struct BenchmarkResultsView: View {
  @Bindable var viewModel: BenchmarkViewModel

  private var maxSubsystemScore: Double {
    guard let result = viewModel.result else { return 1000 }
    return max(result.subsystemResults.map(\.score).max() ?? 1000, 1000)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        compositeScoreSection
        Divider()
        hardwareContextRow
        subsystemCards
        runAgainButton
      }
      .padding()
    }
  }

  // MARK: - Composite Score

  private var compositeScoreSection: some View {
    HStack {
      Spacer()
      VStack(spacing: 4) {
        Text("Overall Score")
          .font(.caption)
          .foregroundStyle(.secondary)
          .textCase(.uppercase)

        if let result = viewModel.result {
          Text(result.formattedCompositeScore)
            .font(.system(size: 48, weight: .bold, design: .rounded))
            .monospacedDigit()

          if result.wasCancelled {
            Label(
              "Partial \u{2014} benchmark was cancelled", systemImage: "exclamationmark.triangle"
            )
            .font(.caption)
            .foregroundStyle(.orange)
          }

          if result.thermalWarning {
            Label("Thermal throttling detected", systemImage: "thermometer.sun.fill")
              .font(.caption)
              .foregroundStyle(.orange)
          }

          Text("Completed in \(result.formattedDuration)")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      Spacer()
    }
    .padding(.vertical, 8)
  }

  // MARK: - Hardware Context

  @ViewBuilder
  private var hardwareContextRow: some View {
    if let hw = viewModel.result?.hardwareInfo {
      HStack(spacing: 16) {
        hardwareTag(hw.chipName)
        hardwareTag(hw.formattedCores)
        hardwareTag(hw.formattedMemory)
        hardwareTag("macOS \(hw.macOSVersion)")
      }
      .font(.caption)
      .foregroundStyle(.secondary)
      .padding(.horizontal, 8)
      .padding(.vertical, 6)
      .frame(maxWidth: .infinity)
      .background(.ultraThinMaterial)
      .clipShape(RoundedRectangle(cornerRadius: 6))
    }
  }

  private func hardwareTag(_ text: String) -> some View {
    Text(text)
      .monospacedDigit()
  }

  // MARK: - Subsystem Cards

  @ViewBuilder
  private var subsystemCards: some View {
    if let result = viewModel.result {
      ForEach(result.subsystemResults) { subsystemResult in
        SubsystemScoreCard(
          result: subsystemResult,
          isExpanded: viewModel.expandedSubsystems.contains(subsystemResult.subsystem),
          maxScore: maxSubsystemScore
        ) {
          if viewModel.expandedSubsystems.contains(subsystemResult.subsystem) {
            viewModel.expandedSubsystems.remove(subsystemResult.subsystem)
          } else {
            viewModel.expandedSubsystems.insert(subsystemResult.subsystem)
          }
        }
      }
    }
  }

  // MARK: - Run Again

  private var runAgainButton: some View {
    HStack {
      Spacer()
      Button("Run Again") {
        viewModel.reset()
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      Spacer()
    }
  }
}
