import SwiftUI
import Charts

struct MetricGauge: View {
    let label: String
    let value: Double
    let maxValue: Double
    let color: Color
    let detailText: String
    let history: [Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.0f%%", value))
                    .font(.body)
                    .monospacedDigit()
                    .fontWeight(.medium)
            }

            Gauge(value: value, in: 0...maxValue) {
                EmptyView()
            }
            .gaugeStyle(.linearCapacity)
            .tint(color)

            if !history.isEmpty {
                Chart {
                    ForEach(Array(history.enumerated()), id: \.offset) { index, value in
                        LineMark(
                            x: .value("Time", index),
                            y: .value("Value", value)
                        )
                        .interpolationMethod(.monotone)
                        .foregroundStyle(color.opacity(0.6))
                    }
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: 0...100)
                .frame(height: 24)
            }

            Text(detailText)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(width: 150)
    }
}
