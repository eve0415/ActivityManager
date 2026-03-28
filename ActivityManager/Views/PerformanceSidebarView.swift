import SwiftUI
import Charts

struct PerformanceSidebarView: View {
    @Binding var selectedMetric: PerformanceMetric
    let metrics: SystemMetrics?

    var body: some View {
        ScrollView {
            VStack(spacing: 2) {
                sidebarItem(
                    metric: .cpu,
                    label: "CPU",
                    color: .blue,
                    history: metrics?.cpuHistory,
                    currentValue: metrics?.totalCPUPercent,
                    enabled: true
                )

                sidebarItem(
                    metric: .memory,
                    label: "Memory",
                    color: .green,
                    history: metrics?.memoryHistory,
                    currentValue: metrics?.memoryPressurePercent,
                    enabled: true
                )

                disabledItem(label: "Disk")
                disabledItem(label: "Network")
            }
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private func sidebarItem(
        metric: PerformanceMetric,
        label: String,
        color: Color,
        history: [Double]?,
        currentValue: Double?,
        enabled: Bool
    ) -> some View {
        let isSelected = selectedMetric == metric

        Button {
            selectedMetric = metric
        } label: {
            VStack(spacing: 4) {
                miniSparkline(history: history, color: color)
                    .frame(height: 30)

                if let currentValue {
                    Text(String(format: "%.0f%%", currentValue))
                        .font(.headline)
                        .monospacedDigit()
                } else {
                    Text("--%")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }

                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor.opacity(0.1) : .clear)
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
    }

    @ViewBuilder
    private func miniSparkline(history: [Double]?, color: Color) -> some View {
        if let history, !history.isEmpty {
            let recentPoints = Array(history.suffix(30))
            Chart {
                ForEach(Array(recentPoints.enumerated()), id: \.offset) { index, value in
                    LineMark(
                        x: .value("Time", index),
                        y: .value("Value", value)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(color)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: 0...100)
        } else {
            Rectangle()
                .fill(.quaternary)
                .cornerRadius(4)
        }
    }

    private func disabledItem(label: String) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.tertiary)
            Text("Coming soon")
                .font(.caption2)
                .foregroundStyle(.quaternary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
    }
}
