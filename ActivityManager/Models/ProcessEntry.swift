import Foundation

nonisolated struct ProcessEntry: Identifiable, Hashable, Sendable {
    nonisolated struct Identity: Hashable, Sendable {
        let pid: pid_t
        let startTime: TimeInterval
    }

    let id: Identity
    let parentID: pid_t
    let name: String
    let path: String
    let cpuUsage: Double
    let memoryBytes: UInt64
    let threadCount: Int32
    let architecture: String
    let userName: String

    var memoryMB: Double { Double(memoryBytes) / 1_048_576 }

    var formattedCPU: String {
        if cpuUsage < 0.1 { return "\u{2014}" }
        if cpuUsage >= 100 { return String(format: "%.0f%%", cpuUsage) }
        return String(format: "%.1f%%", cpuUsage)
    }

    var formattedMemory: String {
        formatBytes(memoryBytes, binary: false)
    }

    func formattedMemory(binary: Bool) -> String {
        formatBytes(memoryBytes, binary: binary)
    }
}

nonisolated func formatBytes(_ bytes: UInt64, binary: Bool) -> String {
    let mb: Double
    let gb: Double
    let mbLabel: String
    let gbLabel: String

    if binary {
        mb = Double(bytes) / 1_048_576
        gb = Double(bytes) / 1_073_741_824
        mbLabel = "MiB"
        gbLabel = "GiB"
    } else {
        mb = Double(bytes) / 1_000_000
        gb = Double(bytes) / 1_000_000_000
        mbLabel = "MB"
        gbLabel = "GB"
    }

    if gb >= 1.0 {
        return String(format: "%.1f %@", gb, gbLabel)
    }
    return String(format: "%.0f %@", mb, mbLabel)
}
