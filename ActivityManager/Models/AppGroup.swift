import Foundation

nonisolated struct AppGroup: Identifiable, Sendable {
    let id: String
    let displayName: String
    let bundlePath: String?
    let category: ProcessCategory
    var processes: [ProcessEntry]

    // Pre-computed aggregates (calculated at construction time)
    let totalCPU: Double
    let totalMemoryBytes: UInt64
    let totalThreads: Int32

    var totalMemoryMB: Double {
        Double(totalMemoryBytes) / 1_048_576
    }

    var processCount: Int {
        processes.count
    }

    var formattedCPU: String {
        if totalCPU < 0.1 { return "\u{2014}" }
        if totalCPU >= 100 { return String(format: "%.0f%%", totalCPU) }
        return String(format: "%.1f%%", totalCPU)
    }

    var formattedMemory: String {
        formatBytes(totalMemoryBytes, binary: false)
    }

    func formattedMemory(binary: Bool) -> String {
        formatBytes(totalMemoryBytes, binary: binary)
    }
}
