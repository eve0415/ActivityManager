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
    let totalDiskBytesRead: UInt64?
    let totalDiskBytesWritten: UInt64?

    var totalMemoryMB: Double {
        Double(totalMemoryBytes ?? 0) / 1_048_576
    }

    var processCount: Int {
        processes.count
    }

    var formattedCPU: FormattedMetric { formatCPU(totalCPU) }

    var formattedMemory: FormattedMetric {
        formatBytes(totalMemoryBytes, binary: false)
    }

    func formattedMemory(binary: Bool) -> FormattedMetric {
        formatBytes(totalMemoryBytes, binary: binary)
    }

    func formattedDiskRead(binary: Bool) -> FormattedMetric {
        formatBytes(totalDiskBytesRead, binary: binary)
    }

    func formattedDiskWrite(binary: Bool) -> FormattedMetric {
        formatBytes(totalDiskBytesWritten, binary: binary)
    }
}
