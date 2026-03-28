import Foundation

nonisolated struct AppGroup: Identifiable, Sendable {
    let id: String
    let displayName: String
    let bundlePath: String?
    var processes: [ProcessEntry]

    var totalCPU: Double {
        processes.reduce(0) { $0 + $1.cpuUsage }
    }

    var totalMemoryBytes: UInt64 {
        processes.reduce(0) { $0 + $1.memoryBytes }
    }

    var totalMemoryMB: Double {
        Double(totalMemoryBytes) / 1_048_576
    }

    var totalThreads: Int32 {
        processes.reduce(0) { $0 + $1.threadCount }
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
