import SwiftUI

struct SystemOverviewBar: View {
    let metrics: SystemMetrics?

    var body: some View {
        HStack(spacing: 16) {
            if let metrics {
                MetricGauge(
                    label: "CPU",
                    value: metrics.totalCPUPercent,
                    maxValue: 100,
                    color: .blue,
                    detailText: String(
                        format: "User %.0f%% \u{00B7} Sys %.0f%%",
                        metrics.cpuUserPercent,
                        metrics.cpuSystemPercent
                    ),
                    history: metrics.cpuHistory
                )

                Divider()
                    .frame(height: 50)

                MetricGauge(
                    label: "Memory",
                    value: metrics.memoryPressurePercent,
                    maxValue: 100,
                    color: memoryColor,
                    detailText: memoryDetailText,
                    history: metrics.memoryHistory
                )

                Divider()
                    .frame(height: 50)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Uptime")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(metrics.formattedUptime)
                        .font(.body)
                        .monospacedDigit()
                        .fontWeight(.medium)
                }
            } else {
                ProgressView()
                    .controlSize(.small)
                Text("Loading...")
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    private var memoryColor: Color {
        guard let metrics else { return .green }
        let pressure = metrics.memoryPressurePercent
        if pressure > 85 { return .red }
        if pressure > 65 { return .orange }
        return .green
    }

    private var memoryDetailText: String {
        guard let metrics else { return "" }
        let usedGB = Double(metrics.usedMemoryBytes) / 1_000_000_000
        let totalGB = Double(metrics.totalMemoryBytes) / 1_000_000_000
        let cachedGB = Double(metrics.cachedMemoryBytes) / 1_000_000_000
        return String(format: "%.1f / %.1f GB \u{00B7} Cached: %.1f GB", usedGB, totalGB, cachedGB)
    }
}
