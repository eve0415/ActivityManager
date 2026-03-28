import Foundation

nonisolated struct CoreLayout: Sendable {
    let performanceCores: Int
    let efficiencyCores: Int
    var totalCores: Int { performanceCores + efficiencyCores }
}

nonisolated struct SystemMetrics: Sendable {
    let totalMemoryBytes: UInt64
    let usedMemoryBytes: UInt64
    let cachedMemoryBytes: UInt64
    let activeMemoryBytes: UInt64
    let wiredMemoryBytes: UInt64
    let compressedMemoryBytes: UInt64
    let freeMemoryBytes: UInt64
    let cpuUserPercent: Double
    let cpuSystemPercent: Double
    let cpuIdlePercent: Double
    let uptimeSeconds: TimeInterval
    let cpuHistory: [Double]
    let memoryHistory: [Double]
    let perCoreUsage: [Double]
    let perCoreHistory: [[Double]]
    let coreLayout: CoreLayout
    let processCount: Int

    var totalCPUPercent: Double {
        cpuUserPercent + cpuSystemPercent
    }

    var memoryPressurePercent: Double {
        guard totalMemoryBytes > 0 else { return 0 }
        return Double(usedMemoryBytes) / Double(totalMemoryBytes) * 100
    }

    var formattedUptime: String {
        let totalMinutes = Int(uptimeSeconds) / 60
        let minutes = totalMinutes % 60
        let hours = (totalMinutes / 60) % 24
        let days = totalMinutes / 60 / 24

        if days > 0 {
            return "\(days)d \(hours)h \(minutes)m"
        }
        return "\(hours)h \(minutes)m"
    }
}
