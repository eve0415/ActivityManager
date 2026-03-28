import SwiftUI
import Charts

struct MetricGauge: View {
    let label: String
    let value: Double
    let maxValue: Double
    let color: Color
    let detailText: String
    let history: [Double]
    var isLarge: Bool = false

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

                        if isLarge {
                            AreaMark(
                                x: .value("Time", index),
                                y: .value("Value", value)
                            )
                            .interpolationMethod(.monotone)
                            .foregroundStyle(color.opacity(0.1))
                        }
                    }
                }
                .chartXAxis(isLarge ? .automatic : .hidden)
                .chartYAxis(isLarge ? .automatic : .hidden)
                .chartYScale(domain: 0...100)
                .frame(height: isLarge ? 200 : 24)
            }

            if !isLarge {
                Text(detailText)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: isLarge ? nil : 150)
    }
}
