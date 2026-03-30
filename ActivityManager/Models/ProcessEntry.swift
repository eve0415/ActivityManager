import Foundation

struct FormattedMetric: Sendable {
  let text: String
  let isAvailable: Bool
}

nonisolated func formatCPU(_ value: Double?) -> FormattedMetric {
  guard let value else { return FormattedMetric(text: "\u{2014}", isAvailable: false) }
  if value >= 100 {
    return FormattedMetric(text: String(format: "%.0f%%", value), isAvailable: true)
  }
  return FormattedMetric(text: String(format: "%.1f%%", value), isAvailable: true)
}

nonisolated func formatBytes(_ bytes: UInt64?, binary: Bool) -> FormattedMetric {
  guard let bytes else { return FormattedMetric(text: "\u{2014}", isAvailable: false) }
  return FormattedMetric(text: formatBytes(bytes, binary: binary), isAvailable: true)
}

nonisolated func formatThreads(_ count: Int32?) -> FormattedMetric {
  guard let count else { return FormattedMetric(text: "\u{2014}", isAvailable: false) }
  return FormattedMetric(text: "\(count)", isAvailable: true)
}

// MARK: - Throughput Formatting

nonisolated func formatThroughput(_ bytesPerSec: Double, binary: Bool) -> String {
  let divisor: Double = binary ? 1024 : 1000
  let units: [(String, String)] =
    binary
    ? [("B/s", "B/s"), ("KiB/s", "KiB/s"), ("MiB/s", "MiB/s"), ("GiB/s", "GiB/s")]
    : [("B/s", "B/s"), ("KB/s", "KB/s"), ("MB/s", "MB/s"), ("GB/s", "GB/s")]

  var value = bytesPerSec
  for i in 0..<units.count {
    if value < divisor || i == units.count - 1 {
      if i == 0 {
        return String(format: "%.0f %@", value, units[i].0)
      }
      return String(format: "%.1f %@", value, units[i].0)
    }
    value /= divisor
  }
  guard let last = units.last else { return "0 B/s" }
  return String(format: "%.1f %@", value, last.0)
}

// MARK: - Process Entry

nonisolated struct ProcessEntry: Identifiable, Hashable, Sendable {
  nonisolated struct Identity: Hashable, Sendable {
    let pid: pid_t
    let startTime: TimeInterval
  }

  let id: Identity
  let parentID: pid_t
  let name: String
  let path: String
  let cpuUsage: Double?
  let memoryBytes: UInt64?
  let threadCount: Int32?
  let architecture: String
  let userName: String
  let diskReadRate: Double?
  let diskWriteRate: Double?
  var diskPercent: Double?

  var memoryMB: Double { Double(memoryBytes ?? 0) / 1_048_576 }

  var formattedCPU: FormattedMetric { formatCPU(cpuUsage) }
  var formattedDiskPercent: FormattedMetric { formatCPU(diskPercent) }

  func formattedMemory(binary: Bool) -> FormattedMetric {
    formatBytes(memoryBytes, binary: binary)
  }

  func formattedDiskRead(binary: Bool) -> FormattedMetric {
    guard let rate = diskReadRate else {
      return FormattedMetric(text: "\u{2014}", isAvailable: false)
    }
    return FormattedMetric(text: formatThroughput(rate, binary: binary), isAvailable: true)
  }

  func formattedDiskWrite(binary: Bool) -> FormattedMetric {
    guard let rate = diskWriteRate else {
      return FormattedMetric(text: "\u{2014}", isAvailable: false)
    }
    return FormattedMetric(text: formatThroughput(rate, binary: binary), isAvailable: true)
  }
}

nonisolated func formatBytes(_ bytes: UInt64, binary: Bool) -> String {
  let megabytes: Double
  let gigabytes: Double
  let mbLabel: String
  let gbLabel: String

  if binary {
    megabytes = Double(bytes) / 1_048_576
    gigabytes = Double(bytes) / 1_073_741_824
    mbLabel = "MiB"
    gbLabel = "GiB"
  } else {
    megabytes = Double(bytes) / 1_000_000
    gigabytes = Double(bytes) / 1_000_000_000
    mbLabel = "MB"
    gbLabel = "GB"
  }

  if gigabytes >= 1.0 {
    return String(format: "%.1f %@", gigabytes, gbLabel)
  }
  return String(format: "%.0f %@", megabytes, mbLabel)
}
