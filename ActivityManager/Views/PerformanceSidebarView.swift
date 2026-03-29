import SwiftUI
import Charts

struct PerformanceSidebarView: View {
    @Binding var selectedMetric: PerformanceMetric
    let metrics: SystemMetrics?
    var binary: Bool = false

    var body: some View {
        ScrollView {
            VStack(spacing: 2) {
                sidebarItem(
                    metric: .cpu,
                    label: "CPU",
                    color: .blue,
                    history: metrics?.cpuHistory,
                    currentValue: metrics?.totalCPUPercent,
                    valueFormatter: { String(format: "%.0f%%", $0) },
                    fixedScale: true
                )

                sidebarItem(
                    metric: .memory,
                    label: "Memory",
                    color: .green,
                    history: metrics?.memoryHistory,
                    currentValue: metrics?.memoryPressurePercent,
                    valueFormatter: { String(format: "%.0f%%", $0) },
                    fixedScale: true
                )

                sidebarItem(
                    metric: .disk,
                    label: "Disk",
                    color: .orange,
                    history: metrics.map { m in
                        m.diskReadHistory.enumerated().map { i, r in
                            r + (m.diskWriteHistory.indices.contains(i) ? m.diskWriteHistory[i] : 0)
                        }
                    },
                    currentValue: metrics?.totalDiskBytesPerSec,
                    valueFormatter: { formatThroughput($0, binary: binary) },
                    fixedScale: false
                )

                sidebarItem(
                    metric: .network,
                    label: "Network",
                    color: .purple,
                    history: metrics.map { m in
                        m.netInHistory.enumerated().map { i, r in
                            r + (m.netOutHistory.indices.contains(i) ? m.netOutHistory[i] : 0)
                        }
                    },
                    currentValue: metrics?.totalNetBytesPerSec,
                    valueFormatter: { formatThroughput($0, binary: binary) },
                    fixedScale: false
                )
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
        valueFormatter: @escaping (Double) -> String,
        fixedScale: Bool
    ) -> some View {
        let isSelected = selectedMetric == metric

        Button {
            selectedMetric = metric
        } label: {
            VStack(spacing: 4) {
                miniSparkline(history: history, color: color, fixedScale: fixedScale)
                    .frame(height: 30)

                if let currentValue {
                    Text(valueFormatter(currentValue))
                        .font(.headline)
                        .monospacedDigit()
                } else {
                    Text("--")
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
    private func miniSparkline(history: [Double]?, color: Color, fixedScale: Bool) -> some View {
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
            .chartYScale(domain: fixedScale ? 0...100 : 0...(max((recentPoints.max() ?? 0) * 1.2, 1)))
        } else {
            Rectangle()
                .fill(.quaternary)
                .cornerRadius(4)
        }
    }
}
