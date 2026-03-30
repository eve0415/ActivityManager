import Charts
import SwiftUI

struct PerCoreGridView: View {
  let perCoreUsage: [Double]
  let perCoreHistory: [[Double]]
  let coreLayout: CoreLayout

  @State private var availableWidth: CGFloat = 400

  // MARK: - Column Calculation

  private static func columnCount(for coreCount: Int, availableWidth: CGFloat) -> Int {
    let minimumCellWidth: CGFloat = 120
    let spacing: CGFloat = 8
    var cols = max(2, Int(ceil(sqrt(Double(coreCount) * 1.5))))
    cols = min(cols, coreCount)
    while cols > 2 {
      let cellWidth = (availableWidth - spacing * CGFloat(cols - 1)) / CGFloat(cols)
      if cellWidth >= minimumCellWidth { break }
      cols -= 1
    }
    return cols
  }

  private static func gridItems(count: Int) -> [GridItem] {
    Array(repeating: GridItem(.flexible(), spacing: 8), count: count)
  }

  // MARK: - Body

  var body: some View {
    let numColumns = Self.columnCount(
      for: coreLayout.performanceCores,
      availableWidth: availableWidth
    )

    VStack(alignment: .leading, spacing: 16) {
      coreSection(
        title: "Performance Cores",
        count: coreLayout.performanceCores,
        range: 0..<coreLayout.performanceCores,
        color: .blue,
        columns: numColumns
      )

      if coreLayout.efficiencyCores > 0 {
        coreSection(
          title: "Efficiency Cores",
          count: coreLayout.efficiencyCores,
          range: coreLayout.performanceCores..<coreLayout.totalCores,
          color: .green,
          columns: numColumns
        )
      }
    }
    .onGeometryChange(for: CGFloat.self) { proxy in
      proxy.size.width
    } action: { width in
      availableWidth = width
    }
  }

  // MARK: - Sections

  @ViewBuilder
  private func coreSection(
    title: String,
    count: Int,
    range: Range<Int>,
    color: Color,
    columns: Int
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("\(title) (\(count))")
        .font(.subheadline)
        .fontWeight(.medium)
        .foregroundStyle(.secondary)

      LazyVGrid(columns: Self.gridItems(count: min(columns, range.count)), spacing: 8) {
        ForEach(range, id: \.self) { index in
          coreCell(index: index, color: color)
        }
      }
    }
  }

  // MARK: - Cell

  private func coreCell(index: Int, color: Color) -> some View {
    let usage = index < perCoreUsage.count ? perCoreUsage[index] : 0
    let history = index < perCoreHistory.count ? perCoreHistory[index] : []

    return ZStack(alignment: .topLeading) {
      coreAreaChart(history: history, color: color)

      HStack {
        Text("Core \(index)")
          .font(.caption2)
          .foregroundStyle(.secondary)
        Spacer()
        Text(String(format: "%.0f%%", usage))
          .font(.caption)
          .monospacedDigit()
          .fontWeight(.medium)
      }
      .padding(.horizontal, 6)
      .padding(.top, 4)
    }
    .frame(height: 100)
    .background(
      RoundedRectangle(cornerRadius: 6)
        .fill(.quaternary)
    )
    .clipShape(RoundedRectangle(cornerRadius: 6))
  }

  // MARK: - Chart

  @ViewBuilder
  private func coreAreaChart(history: [Double], color: Color) -> some View {
    if !history.isEmpty {
      Chart {
        RuleMark(y: .value("Half", 50))
          .lineStyle(StrokeStyle(lineWidth: 0.5, dash: [4, 3]))
          .foregroundStyle(.secondary.opacity(0.3))

        ForEach(Array(history.enumerated()), id: \.offset) { offset, value in
          AreaMark(
            x: .value("Time", offset),
            y: .value("Usage", value)
          )
          .interpolationMethod(.monotone)
          .foregroundStyle(
            LinearGradient(
              colors: [color.opacity(0.3), color.opacity(0.05)],
              startPoint: .top,
              endPoint: .bottom
            )
          )

          LineMark(
            x: .value("Time", offset),
            y: .value("Usage", value)
          )
          .interpolationMethod(.monotone)
          .foregroundStyle(color.opacity(0.8))
          .lineStyle(StrokeStyle(lineWidth: 1.5))
        }
      }
      .chartXAxis(.hidden)
      .chartYAxis(.hidden)
      .chartYScale(domain: 0...100)
      .padding(.top, 20)
    } else {
      RoundedRectangle(cornerRadius: 6)
        .fill(.quaternary)
    }
  }
}
