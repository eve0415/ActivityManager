import SwiftUI

struct BenchmarkIdleView: View {
  @Bindable var viewModel: BenchmarkViewModel

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        hardwareSummary
        subsystemToggles
        durationEstimate
        runButton
      }
      .padding()
    }
    .task {
      await viewModel.loadHardware()
    }
  }

  // MARK: - Hardware Summary

  private var hardwareSummary: some View {
    GroupBox("System") {
      if let hw = viewModel.hardwareInfo {
        Form {
          LabeledContent("Chip") {
            Text(hw.chipName).monospacedDigit()
          }
          LabeledContent("Cores") {
            Text(hw.formattedCores).monospacedDigit()
          }
          LabeledContent("Memory") {
            Text(hw.formattedMemory).monospacedDigit()
          }
          LabeledContent("Disk") {
            Text(hw.diskModel)
          }
          LabeledContent("macOS") {
            Text(hw.macOSVersion).monospacedDigit()
          }
        }
        .formStyle(.grouped)
      } else {
        ProgressView()
          .frame(maxWidth: .infinity, minHeight: 80)
      }
    }
  }

  // MARK: - Subsystem Toggles

  private var subsystemToggles: some View {
    GroupBox("Subsystems") {
      VStack(alignment: .leading, spacing: 8) {
        subsystemToggle(.cpu, icon: "cpu", color: .blue)
        subsystemToggle(.memory, icon: "memorychip", color: .green)
        subsystemToggle(.disk, icon: "internaldrive", color: .orange)
        subsystemToggle(.network, icon: "network", color: .purple)
      }
      .padding(.vertical, 4)
    }
  }

  private func subsystemToggle(
    _ subsystem: BenchmarkSubsystem, icon: String, color: Color
  ) -> some View {
    Toggle(
      isOn: Binding(
        get: { viewModel.isSubsystemEnabled(subsystem) },
        set: { _ in viewModel.toggleSubsystem(subsystem) }
      )
    ) {
      Label(subsystem.displayName, systemImage: icon)
        .foregroundStyle(color)
    }
  }

  // MARK: - Duration & Run

  private var durationEstimate: some View {
    Text("Estimated duration: \(viewModel.config.formattedEstimatedDuration)")
      .font(.caption)
      .foregroundStyle(.secondary)
      .monospacedDigit()
  }

  private var runButton: some View {
    HStack {
      Spacer()
      Button("Run Benchmark") {
        viewModel.startBenchmark()
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .disabled(viewModel.config.enabledSubsystems.isEmpty)
      Spacer()
    }
  }
}
