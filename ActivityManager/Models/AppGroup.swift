import Foundation

nonisolated struct AppGroup: Identifiable, Sendable {
  let id: String
  let displayName: String
  let bundlePath: String?
  let category: ProcessCategory
  var processes: [ProcessEntry]

  // Pre-computed aggregates (calculated at construction time)
  let totalCPU: Double?
  let totalMemoryBytes: UInt64?
  let totalThreads: Int32?
  let totalDiskReadRate: Double?
  let totalDiskWriteRate: Double?
  var totalDiskPercent: Double?

  var totalMemoryMB: Double {
    Double(totalMemoryBytes ?? 0) / 1_048_576
  }

  var processCount: Int {
    processes.count
  }

  var formattedCPU: FormattedMetric { formatCPU(totalCPU) }
  var formattedDiskPercent: FormattedMetric { formatCPU(totalDiskPercent) }

  func formattedMemory(binary: Bool) -> FormattedMetric {
    formatBytes(totalMemoryBytes, binary: binary)
  }

  func formattedDiskRead(binary: Bool) -> FormattedMetric {
    guard let rate = totalDiskReadRate else {
      return FormattedMetric(text: "\u{2014}", isAvailable: false)
    }
    return FormattedMetric(text: formatThroughput(rate, binary: binary), isAvailable: true)
  }

  func formattedDiskWrite(binary: Bool) -> FormattedMetric {
    guard let rate = totalDiskWriteRate else {
      return FormattedMetric(text: "\u{2014}", isAvailable: false)
    }
    return FormattedMetric(text: formatThroughput(rate, binary: binary), isAvailable: true)
  }
}
