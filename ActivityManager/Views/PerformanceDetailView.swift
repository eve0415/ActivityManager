import SwiftUI

struct PerformanceDetailView: View {
    @Bindable var viewModel: ProcessListViewModel

    var body: some View {
        if let metrics = viewModel.systemMetrics {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch viewModel.selectedPerformanceMetric {
                    case .cpu:
                        cpuDetail(metrics: metrics)
                    case .memory:
                        memoryDetail(metrics: metrics)
                    case .disk:
                        DiskDetailView(
                            metrics: metrics,
                            selectedDiskIDs: $viewModel.selectedDiskIDs,
                            binary: viewModel.useBinaryUnits
                        )
                    case .network:
                        NetworkDetailView(
                            metrics: metrics,
                            selectedInterfaceIDs: $viewModel.selectedInterfaceIDs,
                            binary: viewModel.useBinaryUnits
                        )
                    }
                }
                .padding()
            }
        } else {
            loadingState
        }
    }

    // MARK: - CPU Detail

    @ViewBuilder
    private func cpuDetail(metrics: SystemMetrics) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("CPU")
                .font(.title)
                .fontWeight(.semibold)
            Spacer()
            Text(String(format: "%.1f%%", metrics.totalCPUPercent))
                .font(.title2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }

        if viewModel.showPerCore {
            PerCoreGridView(
                perCoreUsage: metrics.perCoreUsage,
                perCoreHistory: metrics.perCoreHistory,
                coreLayout: metrics.coreLayout
            )
        } else {
            MetricGauge(
                label: "CPU Usage",
                value: metrics.totalCPUPercent,
                maxValue: 100,
                color: .blue,
                detailText: "",
                history: metrics.cpuHistory,
                isLarge: true
            )
        }

        Toggle("Show Per-Core", isOn: $viewModel.showPerCore)
            .toggleStyle(.switch)
            .controlSize(.small)

        cpuStatsGrid(metrics: metrics)
    }

    @ViewBuilder
    private func cpuStatsGrid(metrics: SystemMetrics) -> some View {
        Form {
            LabeledContent("Cores") {
                Text("\(metrics.coreLayout.performanceCores)P + \(metrics.coreLayout.efficiencyCores)E")
                    .monospacedDigit()
            }
            LabeledContent("Processes") {
                Text("\(metrics.processCount)")
                    .monospacedDigit()
            }
            LabeledContent("User") {
                Text(String(format: "%.1f%%", metrics.cpuUserPercent))
                    .monospacedDigit()
            }
            LabeledContent("System") {
                Text(String(format: "%.1f%%", metrics.cpuSystemPercent))
                    .monospacedDigit()
            }
            LabeledContent("Uptime") {
                Text(metrics.formattedUptime)
                    .monospacedDigit()
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Memory Detail

    @ViewBuilder
    private func memoryDetail(metrics: SystemMetrics) -> some View {
        let usedGB = Double(metrics.usedMemoryBytes) / 1_000_000_000
        let totalGB = Double(metrics.totalMemoryBytes) / 1_000_000_000

        HStack(alignment: .firstTextBaseline) {
            Text("Memory")
                .font(.title)
                .fontWeight(.semibold)
            Spacer()
            Text(String(format: "%.1f / %.1f GB", usedGB, totalGB))
                .font(.title2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }

        MetricGauge(
            label: "Memory Pressure",
            value: metrics.memoryPressurePercent,
            maxValue: 100,
            color: memoryColor(for: metrics),
            detailText: "",
            history: metrics.memoryHistory,
            isLarge: true
        )

        MemoryCompositionBar(
            active: metrics.activeMemoryBytes,
            wired: metrics.wiredMemoryBytes,
            compressed: metrics.compressedMemoryBytes,
            cached: metrics.cachedMemoryBytes,
            free: metrics.freeMemoryBytes,
            total: metrics.totalMemoryBytes
        )

        memoryStatsGrid(metrics: metrics)
    }

    @ViewBuilder
    private func memoryStatsGrid(metrics: SystemMetrics) -> some View {
        Form {
            LabeledContent("In Use") {
                Text(formatGB(metrics.usedMemoryBytes))
                    .monospacedDigit()
            }
            LabeledContent("Cached") {
                Text(formatGB(metrics.cachedMemoryBytes))
                    .monospacedDigit()
            }
            LabeledContent("Wired") {
                Text(formatGB(metrics.wiredMemoryBytes))
                    .monospacedDigit()
            }
            LabeledContent("Compressed") {
                Text(formatGB(metrics.compressedMemoryBytes))
                    .monospacedDigit()
            }
            LabeledContent("Free") {
                Text(formatGB(metrics.freeMemoryBytes))
                    .monospacedDigit()
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Helpers

    private var loadingState: some View {
        ContentUnavailableView {
            Label("Loading Metrics", systemImage: "chart.bar.xaxis")
        } description: {
            Text("Waiting for system data...")
        }
    }

    private func memoryColor(for metrics: SystemMetrics) -> Color {
        let pressure = metrics.memoryPressurePercent
        if pressure > 85 { return .red }
        if pressure > 65 { return .orange }
        return .green
    }

    private func formatGB(_ bytes: UInt64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
    }
}
