import SwiftUI

struct ProcessSectionHeader: View {
  let category: ProcessCategory
  let groups: [AppGroup]
  let isCollapsed: Bool
  let useBinaryUnits: Bool
  var showThreads: Bool = false
  var showPID: Bool = false
  var showProcessCount: Bool = false
  var showArchitecture: Bool = false
  var showDiskPercent: Bool = false
  var showDiskRead: Bool = false
  var showDiskWrite: Bool = false
  let onToggle: () -> Void

  private var totalCPU: Double? {
    let measured = groups.compactMap(\.totalCPU)
    return measured.isEmpty ? nil : measured.reduce(0.0, +)
  }

  private var totalMemory: UInt64? {
    let measured = groups.compactMap(\.totalMemoryBytes)
    return measured.isEmpty ? nil : measured.reduce(0, +)
  }

  private var totalDiskPercent: Double? {
    let measured = groups.compactMap(\.totalDiskPercent)
    return measured.isEmpty ? nil : measured.reduce(0.0, +)
  }

  private var totalDiskReadRate: Double? {
    let measured = groups.compactMap(\.totalDiskReadRate)
    return measured.isEmpty ? nil : measured.reduce(0.0, +)
  }

  private var totalDiskWriteRate: Double? {
    let measured = groups.compactMap(\.totalDiskWriteRate)
    return measured.isEmpty ? nil : measured.reduce(0.0, +)
  }

  private var totalThreads: Int32? {
    let measured = groups.compactMap(\.totalThreads)
    return measured.isEmpty ? nil : measured.reduce(0, +)
  }

  private var totalProcessCount: Int? {
    groups.isEmpty ? nil : groups.reduce(0) { $0 + $1.processCount }
  }

  private var groupCount: Int {
    groups.count
  }

  var body: some View {
    Button(action: onToggle) {
      HStack(spacing: 8) {
        Image(systemName: "chevron.right")
          .font(.caption2)
          .foregroundStyle(.secondary)
          .rotationEffect(.degrees(isCollapsed ? 0 : 90))

        Text(category.displayName)
          .font(.callout)
          .fontWeight(.semibold)

        Text("(\(groupCount))")
          .font(.callout)
          .foregroundStyle(.secondary)

        Spacer()

        let cpu = formatCPU(totalCPU)
        StatCell(
          value: cpu.text,
          width: 70,
          color: cpuColor,
          isAvailable: cpu.isAvailable
        )

        let mem = formatBytes(totalMemory, binary: useBinaryUnits)
        StatCell(
          value: mem.text,
          width: 80,
          isAvailable: mem.isAvailable
        )

        if showThreads {
          let threads = formatThreads(totalThreads)
          StatCell(value: threads.text, width: 60, isAvailable: threads.isAvailable)
        }
        if showPID {
          StatCell(value: "\u{2014}", width: 60, isAvailable: false)
        }
        if showProcessCount {
          if let count = totalProcessCount {
            StatCell(value: "\(count)", width: 40)
          } else {
            StatCell(value: "\u{2014}", width: 40, isAvailable: false)
          }
        }
        if showArchitecture {
          StatCell(value: "\u{2014}", width: 70, isAvailable: false)
        }

        if showDiskPercent {
          let dp = formatCPU(totalDiskPercent)
          StatCell(
            value: dp.text, width: 70, color: diskPercentColor, isAvailable: dp.isAvailable)
        }
        if showDiskRead {
          let diskRead = formattedTotalDiskRead
          StatCell(value: diskRead.text, width: 80, isAvailable: diskRead.isAvailable)
        }
        if showDiskWrite {
          let diskWrite = formattedTotalDiskWrite
          StatCell(value: diskWrite.text, width: 80, isAvailable: diskWrite.isAvailable)
        }
      }
      .padding(.vertical, 6)
      .padding(.horizontal, 16)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .background(.quaternary.opacity(0.5))
  }

  private var formattedTotalDiskRead: FormattedMetric {
    guard let rate = totalDiskReadRate else {
      return FormattedMetric(text: "\u{2014}", isAvailable: false)
    }
    return FormattedMetric(text: formatThroughput(rate, binary: useBinaryUnits), isAvailable: true)
  }

  private var formattedTotalDiskWrite: FormattedMetric {
    guard let rate = totalDiskWriteRate else {
      return FormattedMetric(text: "\u{2014}", isAvailable: false)
    }
    return FormattedMetric(text: formatThroughput(rate, binary: useBinaryUnits), isAvailable: true)
  }

  private var diskPercentColor: Color? {
    guard let totalDiskPercent else { return nil }
    if totalDiskPercent > 70 { return .red }
    if totalDiskPercent > 30 { return .orange }
    return nil
  }

  private var cpuColor: Color? {
    guard let totalCPU else { return nil }
    if totalCPU > 70 { return .red }
    if totalCPU > 30 { return .orange }
    return nil
  }
}
