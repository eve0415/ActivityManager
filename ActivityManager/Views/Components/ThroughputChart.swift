import SwiftUI
import Charts

struct ThroughputChart: View {
    let primaryHistory: [Double]
    let secondaryHistory: [Double]
    let primaryColor: Color
    let secondaryColor: Color
    let primaryLabel: String
    let secondaryLabel: String
    var isLarge: Bool = true
    let formatValue: (Double) -> String

    private var maxValue: Double {
        let allValues = primaryHistory + secondaryHistory
        let peak = allValues.max() ?? 0
        return max(peak * 1.2, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !primaryHistory.isEmpty || !secondaryHistory.isEmpty {
                Chart {
                    ForEach(Array(primaryHistory.enumerated()), id: \.offset) { index, value in
                        LineMark(
                            x: .value("Time", index),
                            y: .value("Value", value),
                            series: .value("Series", primaryLabel)
                        )
                        .interpolationMethod(.monotone)
                        .foregroundStyle(primaryColor)

                        if isLarge {
                            AreaMark(
                                x: .value("Time", index),
                                y: .value("Value", value),
                                series: .value("Series", primaryLabel)
                            )
                            .interpolationMethod(.monotone)
                            .foregroundStyle(primaryColor.opacity(0.1))
                        }
                    }

                    ForEach(Array(secondaryHistory.enumerated()), id: \.offset) { index, value in
                        LineMark(
                            x: .value("Time", index),
                            y: .value("Value", value),
                            series: .value("Series", secondaryLabel)
                        )
                        .interpolationMethod(.monotone)
                        .foregroundStyle(secondaryColor)

                        if isLarge {
                            AreaMark(
                                x: .value("Time", index),
                                y: .value("Value", value),
                                series: .value("Series", secondaryLabel)
                            )
                            .interpolationMethod(.monotone)
                            .foregroundStyle(secondaryColor.opacity(0.1))
                        }
                    }
                }
                .chartXAxis(isLarge ? .automatic : .hidden)
                .chartYAxis(isLarge ? .automatic : .hidden)
                .chartYScale(domain: 0...maxValue)
                .chartYAxis {
                    if isLarge {
                        AxisMarks(position: .leading) { value in
                            AxisValueLabel {
                                if let v = value.as(Double.self) {
                                    Text(formatValue(v))
                                        .font(.caption2)
                                }
                            }
                            AxisGridLine()
                        }
                    }
                }
                .frame(height: isLarge ? 200 : 30)

                if isLarge {
                    HStack(spacing: 16) {
                        HStack(spacing: 4) {
                            Circle().fill(primaryColor).frame(width: 8, height: 8)
                            Text(primaryLabel).font(.caption).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 4) {
                            Circle().fill(secondaryColor).frame(width: 8, height: 8)
                            Text(secondaryLabel).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .cornerRadius(4)
                    .frame(height: isLarge ? 200 : 30)
            }
        }
    }
}
