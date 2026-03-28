import SwiftUI
import Charts

struct PerCoreGridView: View {
    let perCoreUsage: [Double]
    let perCoreHistory: [[Double]]
    let coreLayout: CoreLayout

    private let columns = [GridItem(.adaptive(minimum: 90))]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            coreSection(
                title: "Performance Cores",
                range: 0..<coreLayout.performanceCores,
                color: .blue
            )

            if coreLayout.efficiencyCores > 0 {
                coreSection(
                    title: "Efficiency Cores",
                    range: coreLayout.performanceCores..<coreLayout.totalCores,
                    color: .green
                )
            }
        }
    }

    @ViewBuilder
    private func coreSection(title: String, range: Range<Int>, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundStyle(.secondary)

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(range, id: \.self) { index in
                    coreCell(index: index, color: color)
                }
            }
        }
    }

    private func coreCell(index: Int, color: Color) -> some View {
        VStack(spacing: 2) {
            coreSparkline(index: index, color: color)
                .frame(width: 80, height: 50)

            Text("Core \(index)")
                .font(.caption2)
                .foregroundStyle(.secondary)

            let usage = index < perCoreUsage.count ? perCoreUsage[index] : 0
            Text(String(format: "%.0f%%", usage))
                .font(.caption)
                .monospacedDigit()
        }
        .padding(4)
    }

    @ViewBuilder
    private func coreSparkline(index: Int, color: Color) -> some View {
        let history = index < perCoreHistory.count ? perCoreHistory[index] : []

        if !history.isEmpty {
            Chart {
                ForEach(Array(history.enumerated()), id: \.offset) { offset, value in
                    LineMark(
                        x: .value("Time", offset),
                        y: .value("Value", value)
                    )
                    .interpolationMethod(.monotone)
                    .foregroundStyle(color.opacity(0.8))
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
}
